import Testing

@testable import TailscodeCore

@Suite("Vim engine")
struct VimEngineTests {
    @Test("Escape out of typing goes to normal mode, and out of normal mode to the app")
    func escapeLeaves() {
        let box = VimBox("one two", cursor: 7, mode: .insert)
        #expect(box.type("<Esc>") == .handled)
        #expect(box.engine.mode == .normal)
        #expect(box.cursor == 6)
        #expect(box.type("<Esc>") == .leave)
    }

    @Test("A draft with the line ends of another system has them made its own by the first command, which holds")
    func carriageReturnsAreTurned() {
        let box = VimBox("one\r\ntwo\rsix", cursor: 0)
        box.type("vj")
        #expect(box.engine.mode == .visual)
        #expect(box.text == "one\ntwo\nsix")
        box.type("<Esc>Gx")
        #expect(box.text == "one\ntwo\nix")
        box.type("u")
        #expect(box.text == "one\ntwo\nsix")
    }

    @Test("Escape while one command is borrowed from normal mode goes back to typing, not to the app")
    func escapeFromABorrowedCommand() {
        let box = VimBox("hello world", mode: .insert)
        #expect(box.type("<C-o><Esc>") == .handled)
        #expect(box.engine.mode == .insert)
        box.type("x")
        #expect(box.text == "xhello world")
        #expect(box.type("<C-o>d<Esc>") == .handled)
        #expect(box.engine.mode == .insert)
        #expect(box.type("<Esc><Esc>") == .leave)
    }

    @Test("Backspace in replace mode puts back only what this run of it covered", arguments: [
        ("Rab<Right><Right><Right><BS><Esc>", "abllo world", 3), ("Rab<Right><BS><BS>x<Esc>", "axllo world", 1),
        ("Rab<Left><BS><Esc>", "abllo world", 0), ("Rab<Left>c<BS><BS><Esc>", "abllo world", 0),
        ("Rab<CR><BS><Esc>", "abllo world", 1), ("Rab<CR>cd<BS><BS><BS><BS><BS><Esc>", "hello world", 0),
        ("Rab<Del><BS><Esc>", "aelo world", 0), ("Rab cd<C-w><Esc>", "ab lo world", 2),
        ("Rab<Down><BS><Esc>", "aello world", 0),
    ])
    func replaceModePutsBack(_ keys: String, _ text: String, _ cursor: Int) {
        let box = VimBox("hello world")
        box.type(keys)
        #expect(box.text == text)
        #expect(box.cursor == cursor)
    }

    @Test("A paste typed over by replace mode is taken away again, never written over", arguments: [
        ("Rab<C-r>+<BS><Esc>", "XY", "abXlo world"), ("Rab<C-r>+<BS><BS><BS><Esc>", "X\nY", "abllo world"),
    ])
    func replaceModeTakesARegister(_ keys: String, _ clip: String, _ text: String) {
        let box = VimBox("hello world")
        box.clipboard = clip
        box.type(keys)
        #expect(box.text == text)
    }

    @Test("A caret moved while typing ends one change and begins another, for u, for . and for a count", arguments: [
        ("iab<Left>c<Esc>u", "abhello world"), ("iab<Left>c<Esc>uu", "hello world"),
        ("iab<Left><Esc>w.", "abhello abworld"), ("iab<Left>c<Esc>w.", "acbhello cworld"),
        ("3iab<Right>c<Esc>", "abhcello world"), ("3iab<Left><Esc>", "abhello world"),
        ("wshi<Home><Esc>.", "hiello hiorld"), ("Rab<Left>c<Esc>w.", "acllo cworld"),
        ("iab<C-o>wc<Esc>0.", "cabhello cworld"), ("iab<C-o>w<Esc>0.", "ababhello world"),
    ])
    func movedCaretBeginsAnotherChange(_ keys: String, _ text: String) {
        let box = VimBox("hello world")
        box.type(keys)
        #expect(box.text == text)
    }

    @Test("A press while typing is a moved caret too, though no key said so")
    func pressWhileTypingBeginsAnotherChange() {
        let box = VimBox("hello world")
        box.type("iab")
        box.engine.awaitPointer(text: box.text, cursor: box.cursor)
        box.cursor = 8
        box.type("c<Esc>")
        #expect(box.text == "abhello cworld")
        box.type("0.")
        #expect(box.text == "cabhello cworld")
        box.type("uu")
        #expect(box.text == "abhello world")
        box.type("u")
        #expect(box.text == "hello world")
    }

    @Test("What a hand took back and typed again is typed again by .")
    func repeatsWhatWasRetyped() {
        let box = VimBox("hello world", cursor: 5)
        box.type("i<BS>o!<Esc>$.")
        #expect(box.text == "hello! woro!d")
    }

    @Test("A yank into a register of its own leaves register 0 alone")
    func registerZeroIsThePlainYank() {
        let box = VimBox("one two")
        box.type("yw\"+yy\"0P")
        #expect(box.text == "one one two")
    }

    @Test("Escape in a box nothing was written in leaves at once")
    func escapeOnNothingLeaves() {
        #expect(VimBox("", mode: .insert).type("<Esc>") == .leave)
    }

    @Test("A draft emptied by a command keeps the keyboard, so u can bring it back")
    func emptiedDraftComesBack() {
        let box = VimBox("a long thought", cursor: 3)
        box.type("dd")
        #expect(box.text == "")
        #expect(box.type("i<Esc>") == .handled)
        box.type("u")
        #expect(box.text == "a long thought")
    }

    @Test("Escape gives up a half-typed command before it gives up the box")
    func escapeCancelsFirst() {
        let box = VimBox("one two")
        #expect(box.type("2d<Esc>") == .handled)
        #expect(!box.engine.awaitsMore)
        #expect(box.type("w<Esc>") == .leave)
        #expect(box.text == "one two")
    }

    @Test(
        "What is said about Escape is what Escape does, after any key",
        arguments: ["ihello<Esc>bvwd", "a<Esc>ddu", "iab<BS><BS>", "i<C-o>wx", "Vjd", "cwnew<Esc>.", "Rxy<Esc>"])
    func escapeIsForetold(_ keys: String) {
        let steps = keys.replacing(#/<[^>]+>|./#) { "\($0.output)\u{1F}" }.split(separator: "\u{1F}").map(String.init)
        for start in ["", "one two"] {
            for count in 0...steps.count {
                let box = VimBox(start)
                for step in steps.prefix(count) { box.type(step) }
                guard !box.engine.awaitsMore else { continue }
                let foretold = box.engine.leavesOnEscape(holding: box.text)
                #expect((box.type("<Esc>") == .leave) == foretold, "\(start.debugDescription) after \(steps.prefix(count).joined())")
            }
        }
    }

    @Test("A press moves the block and ends a selection, a drag is one the next key works on")
    func pointerIsFollowed() {
        let box = VimBox("one two three", cursor: 0)
        box.engine.followPointer(text: box.text, cursor: 4, selected: nil)
        #expect(box.engine.document.cursor == 4)
        box.engine.followPointer(text: box.text, cursor: 7, selected: 4..<7)
        #expect(box.engine.mode == .visual)
        #expect(box.engine.selection == 4..<7)
        box.engine.followPointer(text: box.text, cursor: 7, selected: nil)
        #expect(box.engine.mode == .normal)
        #expect(box.engine.document.cursor == 7)
        box.engine.followPointer(text: box.text, cursor: 4, selected: 4..<8)
        #expect(box.engine.document.cursor == 4)
        #expect(box.engine.selection == 4..<8)
        box.cursor = 4
        box.type("d")
        #expect(box.text == "one three")
        #expect(box.engine.mode == .normal)
    }

    @Test("Vim's own caret and selection are no news, and a half-typed command outlives them")
    func ownCaretIsNoPointer() {
        let box = VimBox("one two three", cursor: 4)
        box.type("2")
        box.engine.followPointer(text: box.text, cursor: 4, selected: nil)
        #expect(box.engine.awaitsMore)
        box.engine.followPointer(text: box.text, cursor: 0, selected: nil)
        #expect(!box.engine.awaitsMore)
        box.engine.reset(to: "one", cursor: 1, mode: .insert)
        box.engine.followPointer(text: "one", cursor: 3, selected: 0..<3)
        #expect(box.engine.mode == .insert)
    }

    @Test("The badge says the command so far")
    func pendingIsShown() {
        let box = VimBox("one two three")
        box.type("\"a2d")
        #expect(box.engine.pending == "\"a2d")
        #expect(box.engine.caret == .underline)
        box.type("w")
        #expect(box.engine.pending == "")
        #expect(box.engine.caret == .block)
    }

    @Test("Letters go to the text view while typing and never while commanding")
    func lettersNeverLeak() {
        let typing = VimBox("", mode: .insert)
        #expect(typing.type("q") == .passThrough)
        let commanding = VimBox("one", cursor: 1)
        for key in "qzZQK&Uö€@[]" {
            #expect(commanding.type(String(key)) != .passThrough, "\(key) typed itself")
            commanding.type("<Esc>")
        }
        #expect(commanding.text == "one")
    }

    @Test("Enter in normal mode sends, and with a command half-typed it only drops it")
    func enterSends() {
        #expect(VimBox("one").type("<CR>") == .send)
        #expect(VimBox("one").type("2<CR>") == .handled)
    }

    @Test("What vim takes is reported once, and a command that found nothing reports nothing")
    func copiesOnce() {
        let box = VimBox("one two")
        box.type("yw")
        #expect(box.engine.copied == "one ")
        box.type("l")
        #expect(box.engine.copied == nil)
        box.type("di(")
        #expect(box.engine.copied == nil)
        #expect(box.clipboard == "one ")
    }

    @Test("Only a key that would put the clipboard down asks for it")
    func asksForTheClipboardWhenItIsRead() {
        let engine = VimBox("one").engine
        #expect(engine.readsClipboard(VimKey(character: "p")))
        #expect(!engine.readsClipboard(VimKey(character: "d")))
        let named = VimBox("one")
        named.type("\"a")
        #expect(!named.engine.readsClipboard(VimKey(character: "p")))
        let typing = VimBox("one", mode: .insert)
        #expect(!typing.engine.readsClipboard(VimKey(character: "p")))
        typing.type("<C-r>")
        #expect(typing.engine.readsClipboard(VimKey(character: "+")))
    }

    @Test("A paste or a dictation is one step for u, and the draft before it is kept")
    func outsideEditsUndo() {
        let box = VimBox("one", cursor: 0)
        box.type("x")
        box.text = "nepasted"
        box.cursor = 8
        box.engine.syncFromEditor(text: box.text, cursor: box.cursor)
        box.type("u")
        #expect(box.text == "ne")
        box.type("u")
        #expect(box.text == "one")
    }

    @Test("What the box made of a command is what the command did, both ways through u and ctrl+r")
    func boxMayMendWhatVimWrote() {
        let box = VimBox("ask X now")
        box.type("yyp")
        #expect(box.text == "ask X now\nask X now")
        box.text = "ask X now\nask  now"
        box.cursor = 10
        box.engine.amendFromEditor(text: box.text, cursor: box.cursor)
        box.type("u")
        #expect(box.text == "ask X now")
        box.type("<C-r>")
        #expect(box.text == "ask X now\nask  now")
        box.type("u")
        #expect(box.text == "ask X now")
    }

    @Test("j and k step down the rows the box draws and keep their place across a short one")
    func goesByDrawnRows() {
        let box = VimBox("abcdefghij", cursor: 3)
        box.engine.drawnLine = rows(of: 4, in: box)
        box.type("j")
        #expect(box.cursor == 7)
        box.type("j")
        #expect(box.cursor == 9)
        box.type("k")
        #expect(box.cursor == 7)
        #expect(box.type("2j") == .handled)
        #expect(box.cursor == 7)
        box.type("$gk")
        #expect(box.cursor == 7)
        box.type("0dj")
        #expect(box.text == "abcdefghij")
    }

    @Test("An operator over j takes whole lines however many rows they are drawn on")
    func operatorsGoByLines() {
        let box = VimBox("abcdefghij\nkl\nmn", cursor: 0)
        box.engine.drawnLine = rows(of: 4, in: box)
        box.type("dj")
        #expect(box.text == "mn")
    }

    @Test("A selection of whole lines grows by lines, not by the rows they are drawn on")
    func wholeLinesGoByLines() {
        let box = VimBox("abcdefghij\nkl\nmn", cursor: 0)
        box.engine.drawnLine = rows(of: 4, in: box)
        box.type("Vjd")
        #expect(box.text == "mn")
    }

    /// A box that wraps every so many characters, for rows without a window.
    private func rows(of width: Int, in box: VimBox) -> (Int, Int, Double?) -> (offset: Int, aim: Double)? {
        { [unowned box] offset, rows, aim in
            var starts: [(start: Int, count: Int)] = []
            var at = 0
            for line in box.text.split(separator: "\n", omittingEmptySubsequences: false) {
                for start in stride(from: 0, to: max(1, line.count), by: width) {
                    starts.append((at + start, min(width, line.count - start)))
                }
                at += line.count + 1
            }
            guard let row = starts.lastIndex(where: { $0.start <= offset }), starts.indices.contains(row + rows) else {
                return nil
            }
            let wanted = aim ?? Double(offset - starts[row].start)
            let target = starts[row + rows]
            return (target.start + min(max(0, target.count - 1), wanted == .infinity ? .max : Int(wanted)), wanted)
        }
    }
}

@Suite("Whose key it is in the box")
struct VimRoutingTests {
    private let keys = ShortcutSet.build(overrides: [:])

    private func route(
        _ spec: String, in engine: VimEngine, after pending: String? = nil, keys: ShortcutSet? = nil
    ) throws -> VimRoute {
        let chord = try #require(KeySpec.parse(spec)?.chords.first)
        let held = pending.flatMap { KeySpec.parse($0)?.chords } ?? []
        let shifted = chord.shift ? Keymap.scalar(chord.keyval)?.uppercased().first : nil
        return engine.route(
            VimKey(keyval: chord.keyval, control: chord.control, character: shifted), chord: chord,
            keys: keys ?? self.keys, pending: held)
    }

    private func normal(_ text: String = "one\ntwo") -> VimEngine { VimBox(text).engine }

    @Test("Every letter the app has a meaning for is vim's in the box")
    func plainKeysAreVims() throws {
        let engine = normal()
        for key in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789$^%{}()[]/;,.<>=~'\"`*#+-_|" {
            #expect(try route(String(key), in: engine) == .vim, "\(key) went to the app")
        }
    }

    @Test("The app keeps its chords, its help, its commands and Tab")
    func appKeepsItsOwn() throws {
        let engine = normal()
        #expect(try route("?", in: engine) == .run(.toggleHelp))
        #expect(try route(":", in: engine) == .run(.commandPalette))
        #expect(try route("tab", in: engine) == .run(.cycleForward))
        #expect(try route("ctrl+d", in: engine) == .run(.halfPageDown))
        #expect(try route("ctrl+n", in: engine) == .run(.selectNext))
        #expect(try route("f11", in: engine) == .run(.toggleFullscreen))
        #expect(try route("f7", in: engine) == .nothing)
    }

    @Test("A chord in flight outranks vim, and an unknown second key does nothing")
    func sequencesFinish() throws {
        let engine = normal()
        guard case .pending = try route("ctrl+w", in: engine) else {
            Issue.record("ctrl+w did not wait")
            return
        }
        #expect(try route("v", in: engine, after: "ctrl+w") == .run(.splitPane(.horizontal)))
        #expect(try route("ctrl+v", in: engine, after: "ctrl+w") == .run(.splitPane(.horizontal)))
        #expect(try route("n", in: engine, after: "ctrl+w") == .nothing)
        #expect(try route("escape", in: engine, after: "ctrl+w") == .nothing)
    }

    @Test("A control only wears the key that does its job while the box has the keyboard")
    func leadsFromTheBox() throws {
        func leads(_ spec: String, _ action: KeyAction, in engine: VimEngine) throws -> Bool {
            engine.leads(try #require(KeySpec.parse(spec)).chords, to: action, keys: keys)
        }
        let engine = normal()
        #expect(try !leads("n", .newChat, in: engine))
        #expect(try !leads("g a", .toggleAgents, in: engine))
        #expect(try leads("ctrl+shift+a", .toggleAgents, in: engine))
        #expect(try leads(":", .commandPalette, in: engine))
        #expect(try leads("ctrl+w v", .splitPane(.horizontal), in: engine))
        let typing = VimBox("one", mode: .insert).engine
        #expect(try !leads(":", .commandPalette, in: typing))
        #expect(try leads("ctrl+shift+a", .toggleAgents, in: typing))
    }

    @Test("A half-typed command keeps the next key, the app's own included")
    func commandsFinish() throws {
        let box = VimBox("one? two\nthree")
        box.type("f")
        #expect(try route("?", in: box.engine) == .vim)
        box.type("?")
        #expect(box.cursor == 3)
    }

    @Test("Typing has vim's chords for the hand on the keys, and the app's for everything else")
    func typingChords() throws {
        let engine = VimBox("one", mode: .insert).engine
        for chord in ["ctrl+w", "ctrl+u", "ctrl+h", "ctrl+o", "ctrl+r"] {
            #expect(try route(chord, in: engine) == .vim, "\(chord) was not vim's")
        }
        #expect(try route("ctrl+f", in: engine) == .run(.findInConversation))
        #expect(try route("ctrl+enter", in: engine) == .run(.send))
        #expect(try route("ctrl+a", in: engine) == .text)
        #expect(try route("f11", in: engine) == .run(.toggleFullscreen))
        #expect(try route("escape", in: engine) == .vim)
    }

    @Test("A chord the person bound for writing is theirs, whatever vim makes of it")
    func boundChordsWin() throws {
        let engine = VimBox("one", mode: .insert).engine
        let theirs = ShortcutSet.build(overrides: ["composer.dictate": ["normal,insert:ctrl+r"]])
        #expect(try route("ctrl+r", in: engine, keys: theirs) == .run(.dictate))
        #expect(try route("ctrl+r", in: normal()) == .vim)
    }

    @Test("On a draft of one row j and k scroll the conversation behind it")
    func oneRowScrolls() throws {
        let one = normal("only one row")
        #expect(try route("j", in: one) == .run(.scrollDown))
        #expect(try route("k", in: one) == .run(.scrollUp))
        #expect(try route("up", in: one) == .run(.scrollUp))
        #expect(try route("j", in: normal()) == .vim)
    }

    @Test("A selection keeps the letters and copies on ctrl+c")
    func selectionKeys() throws {
        let box = VimBox("one two\nthree")
        box.type("v")
        #expect(try route("ctrl+c", in: box.engine) == .vim)
        #expect(try route("j", in: box.engine) == .vim)
        box.type("e<C-c>")
        #expect(box.clipboard == "one")
        #expect(box.engine.mode == .normal)
    }

    @Test("Keypad and dead keys mean what is printed on them")
    func namedKeys() {
        #expect(VimKey(keyval: 0xFFB4, control: false).character == "4")
        #expect(VimKey(keyval: 0xFE52, control: false).character == "^")
        #expect(VimKey(keyval: 0xFF97, control: false).named == .up)
        #expect(VimKey(keyval: 0xFFBE, control: false).character == nil)
        #expect(VimKey(keyval: 0x0100_20AC, control: false).character == "€")
    }
}
