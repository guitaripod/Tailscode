#if DEBUG
    import AppKit
    import CodingAgentKit
    import TailscodeCore

    extension KeyChecks {
        /// Vim in a chat's own box. Core's tests hold the engine to Neovim, so what is proved here is
        /// everything around it: the words, the caret and the selection the text view draws, the
        /// clipboard, chips and undo, and whose each key is by where the keyboard is. Nothing is ever sent.
        static func vimWorksTheBox(_ main: MainWindowController) async throws {
            let editor = main.transcript.composer.editor
            try await theBoxShowsWhatVimDid(editor, main)
            try await aPointerIsFollowed(editor)
            try await theClipboardIsShared(editor)
            try await aChipIsALetter(main)
            try await eachKeyIsWhoseItSays(main)
            try await withoutVimLettersOnlyType(main)
        }

        /// The box holding `words` with the keyboard in it and vim standing on the first letter.
        private static func fill(_ words: String, in editor: PromptEditor) {
            editor.setText(words, caretAtEnd: true)
            editor.vim.reset(to: words, cursor: 0, mode: .normal)
            editor.focus()
            editor.showVim()
            editor.refreshMode()
        }

        /// Where the block stands in the text, and nothing while the caret is the system's own beam.
        private static func block(_ editor: PromptEditor) -> NSRect? {
            editor.caretView.isHidden ? nil : editor.caretView.frame
        }

        private static func badge(_ main: MainWindowController) -> String? {
            func find(_ view: NSView) -> VimBadgeView? {
                (view as? VimBadgeView) ?? view.subviews.lazy.compactMap(find).first
            }
            return find(main.transcript.composer).flatMap { $0.isHidden ? nil : $0.accessibilityLabel() }
        }

        private static func theBoxShowsWhatVimDid(_ editor: PromptEditor, _ main: MainWindowController) async throws {
            func words() -> String { editor.textView.string }
            await press("i")
            try await hold("i goes into the box, typing") { editor.hasFocus && editor.vim.mode == .insert }
            await press("hello world")
            try await hold("letters type: \(words())") { words() == "hello world" }
            try await hold("with the system's own beam") { block(editor) == nil }
            await press("<esc>")
            try await hold("Escape stands on the last letter: \(editor.caret)") { editor.vim.mode == .normal && editor.caret == 10 }
            try await hold("and a block is drawn on it: \(String(describing: block(editor)))") { (block(editor)?.width ?? 0) > 3 }
            try await hold("as the badge says: \(badge(main) ?? "-")") { badge(main) == VimMode.normal.label }
            await press("hhq<esc>")
            try await hold("no key types itself: \(words())") { words() == "hello world" }

            fill("hello world", in: editor)
            await press("dw")
            try await hold("dw: \(words())") { words() == "world" && editor.caret == 0 }
            await press("u")
            try await hold("u takes it back: \(words())") { words() == "hello world" }
            await press("<c-r>")
            try await hold("ctrl+r does it again: \(words())") { words() == "world" }

            fill("one two", in: editor)
            let first = block(editor)?.minX ?? 0
            await press("vl")
            let selected = editor.textView.selectedRange()
            try await hold("v l lights two letters and not three: \(selected)") { selected == NSRange(location: 0, length: 2) }
            try await hold("and the caret still shows where the hand is") { (block(editor)?.minX ?? 0) > first }
            try await hold("the badge says so too: \(badge(main) ?? "-")") { badge(main) == VimMode.visual.label }
            await press("d")
            try await hold("d takes the two: \(words())") { words() == "e two" }

            fill("👩🏽‍🚀 go", in: editor)
            await press("x")
            try await hold("x takes a whole emoji: \(words().debugDescription)") { words() == " go" }
            await press("u$")
            try await hold("and the caret past one is where vim says: \(editor.caret) \(editor.textView.selectedRange())") {
                words() == "👩🏽‍🚀 go" && editor.caret == 3 && editor.textView.selectedRange().location == 9
            }

            fill("one (two three) four", in: editor)
            await press("fwcib")
            try await hold("c i b empties the brackets and types: \(words())") { words() == "one () four" && editor.vim.mode == .insert }
            await press("2<esc>.")
            try await hold("and . does it again: \(words())") { words() == "one (2) four" && editor.vim.mode == .normal }

            fill(String(repeating: "word ", count: 80).trimmingCharacters(in: .whitespaces), in: editor)
            await press("j")
            try await hold("j goes down one drawn row of a wrapped line: \(editor.caret)") { editor.caret > 20 && editor.caret < 390 }
            await press("k")
            try await hold("and k comes back: \(editor.caret)") { editor.caret == 0 }

            fill("one two", in: editor)
            await press("2d")
            try await hold("a half-typed command says so: \(editor.vim.pending)") { editor.vim.pending == "2d" && badge(main)?.contains("2d") == true }
            await press("<esc>")
            try await hold("and Escape drops it") { editor.vim.pending.isEmpty && editor.vim.mode == .normal && editor.hasFocus }
        }

        private static func aPointerIsFollowed(_ editor: PromptEditor) async throws {
            fill("one two three", in: editor)
            let first = block(editor)?.minX ?? 0
            editor.textView.setSelectedRange(NSRange(location: 4, length: 0))
            editor.followPointer()
            try await hold("a press takes the block with it") { (block(editor)?.minX ?? 0) > first && editor.vim.document.cursor == 4 }
            editor.textView.setSelectedRange(NSRange(location: 4, length: 3))
            editor.followPointer()
            try await hold("a drag is a selection of vim's: \(String(describing: editor.vim.selection))") {
                editor.vim.mode == .visual && editor.vim.selection == 4..<7
            }
            await press("d")
            try await hold("which the next key works on: \(editor.textView.string)") { editor.textView.string == "one  three" }
        }

        private static func theClipboardIsShared(_ editor: PromptEditor) async throws {
            func words() -> String { editor.textView.string }
            fill("alpha\nbeta", in: editor)
            await press("yy")
            let held = NSPasteboard.general.string(forType: .string)
            try await hold("yy puts the line on the clipboard: \(held.debugDescription)") { held == "alpha\n" }
            await press("p")
            try await hold("p puts it under: \(words().debugDescription)") { words() == "alpha\nalpha\nbeta" }
            RowKit.copyToClipboard("from elsewhere ")
            await press("P")
            try await hold("P reads what was copied since: \(words().debugDescription)") { words().contains("from elsewhere alpha\nbeta") }

            fill("one two", in: editor)
            await everythingIsDealtWith()
            editor.insertAtCaret("zero ")
            await everythingIsDealtWith()
            try await hold("words put in from elsewhere land at the caret: \(words())") { words() == "zero one two" }
            await press("u")
            try await hold("and u takes them back whole: \(words())") { words() == "one two" }
            editor.textView.undoManager?.undo()
            try await hold("the menu's Undo goes on from there: \(words())") { words() != "one two" }
        }

        private static func aChipIsALetter(_ main: MainWindowController) async throws {
            let editor = main.transcript.composer.editor
            func words() -> String { editor.textView.string }
            func chips() -> [PeerChipAttachment] { editor.chipAttachments }
            fill("ask about it", in: editor)
            let server = PeerServerRef(id: "vim-check", name: "vim", address: nil)
            let chip = PeerChip(name: "Sonnet", model: "sonnet", label: "Sonnet 5.6", server: server)
            editor.insertChip(chip, replacing: NSRange(location: 4, length: 0))
            editor.tellVim()
            guard let placed = chips().first else { throw SelfTestFailure("no chip in the box") }
            await press("$daw")
            try await hold("an edit elsewhere leaves a model's chip the one it was: \(words().debugDescription)") {
                chips().count == 1 && chips().first === placed
            }
            await press("yyp")
            try await hold("a line put again keeps one of its chip: \(words().debugDescription)") { chips().count == 1 && words().contains("\n") }
            await press("u")
            try await hold("and one u goes back past it: \(words().debugDescription)") { !words().contains("\n") }
            await press("dd")
            try await hold("a deleted line takes its chip: \(words().debugDescription)") { chips().isEmpty }
            await press("u")
            try await hold("and u brings the chip home: \(words().debugDescription)") { chips().map(\.chip.label) == [chip.label] }
            await press("ggdG")
            try await hold("the box is empty again") { words().isEmpty && chips().isEmpty }
        }

        /// Vim's while the box has the keyboard, the app's once it has let go.
        private static func eachKeyIsWhoseItSays(_ main: MainWindowController) async throws {
            let composer = main.transcript.composer
            let editor = composer.editor
            func words() -> String { editor.textView.string }
            fill("draft", in: editor)
            await press("<c-w>")
            try await hold("ctrl+w is the app's from normal mode") { main.pendingChords.count == 1 }
            await press("v")
            try await hold("and its v splits, it does not select") { main.splitPanes.paneCount == 2 && editor.vim.mode == .normal }
            await press("<c-w>c")
            try await hold("ctrl+w c closes the split again") { main.splitPanes.paneCount == 1 }

            editor.focus()
            await press("?")
            try await hold("? opens the sheet of keys") { (main.cheatsheet as? KeySheetPanel)?.isVisible == true }
            await press("<esc>")
            try await hold("and Escape closes it, and the box has the keyboard again") {
                (main.cheatsheet as? KeySheetPanel)?.isVisible != true && editor.hasFocus && editor.vim.mode == .normal
            }
            await press("<esc>")
            try await hold("Escape again gives the keys back and keeps the draft: \(words())") { !editor.hasFocus && words() == "draft" }
            try await hold("which the badge says: \(badge(main) ?? "-")") { badge(main) == Localized.text("KEYS") }
            try await hold("and the block is gone from the box") { block(editor) == nil }
            await press("jk")
            try await hold("the app's letters never type: \(words())") { words() == "draft" && !editor.hasFocus }
            await press("A!")
            try await hold("A writes at the end: \(words())") { words() == "draft!" && editor.vim.mode == .insert }
            await press("<esc><esc>I>")
            try await hold("I at the start: \(words())") { words() == ">draft!" && editor.vim.mode == .insert }
            await press("<esc><esc>o")
            try await hold("o opens a line: \(words().debugDescription)") { editor.hasFocus && words() == ">draft!\n" }
            await press("<esc>ggdG")
            try await hold("a box vim emptied keeps the keyboard") { words().isEmpty && editor.hasFocus }
            await press("u")
            try await hold("so u can bring the words back: \(words().debugDescription)") { words().hasPrefix(">draft!") }
            composer.fill(with: "")
            editor.restartVim()
            await press("<esc>")
            try await hold("one Escape leaves an empty box with nothing to bring back") { !editor.hasFocus && main.keyContext() == .normal }
        }

        private static func withoutVimLettersOnlyType(_ main: MainWindowController) async throws {
            let composer = main.transcript.composer
            let editor = composer.editor
            func turnVim(_ on: Bool) {
                UserDefaults.standard.set(on, forKey: "tailscode.vimComposer")
                main.composerPreferencesChanged()
            }
            turnVim(false)
            defer { turnVim(true) }
            try await hold("with vim off there is no badge") { !editor.hasVim && badge(main) == nil }
            await press("i")
            try await hold("i goes to the box") { editor.hasFocus }
            await press("dw")
            try await hold("where letters only type: \(editor.textView.string)") { editor.textView.string == "dw" && block(editor) == nil }
            await press("<esc>")
            try await hold("and Escape leaves in one press") { !editor.hasFocus && main.keyContext() == .normal }
            await press("i<bs><bs><esc>")
            try await hold("the box is empty again: \(editor.textView.string)") { editor.textView.string.isEmpty && !editor.hasFocus }
        }
    }
#endif
