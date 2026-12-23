#if DEBUG
    import AppKit
    import TailscodeCore

    extension KeyChecks {
        /// A page that has the keyboard is typed into as in any browser: what a hand types arrives whole in its
        /// own field, Tab walks its links, and no key is taken for one of the app's. Escape gives the keyboard back,
        /// and the keys that scroll a conversation move the page. What is only about a chat does nothing in such a
        /// pane, and the command line opens there all the same. The page here reaches for the keyboard five times a
        /// second and is not to have it unless it is given, whatever is typed elsewhere meanwhile.
        static func aPageIsTypedInto(_ main: MainWindowController) async throws {
            await press(":")
            await burst("vs<cr>")
            try await hold("a pane for a page opens") { main.splitPanes.paneCount == 2 }
            main.transcript.showWeb(.page(typedPage))
            guard let pane = main.transcript.page else { throw SelfTestFailure("no page in the pane") }
            func says() -> [String] { pane.slot.pageTitle?.components(separatedBy: "|") ?? [] }
            func place() -> Int? { says().count == 3 ? Int(says()[1]) : nil }
            func commands() -> Bool {
                NSApp.keyWindow === main.window && main.keyContext() == .normal && pane.keyboard == .commands
            }
            func sheet() -> KeySheetPanel? { (main.cheatsheet as? KeySheetPanel).flatMap { $0.isVisible ? $0 : nil } }
            try await hold("the page comes in: \(pane.summary.prefix(40))", within: 30) { place() == 0 && !pane.slot.isLoading }
            main.transcript.leaveComposer()
            await press("i")
            try await hold("i goes into the page: \(says())") {
                pane.keyboard == .page && main.keyContext() == .insert && says().last == "INPUT!"
            }
            await press("hello nj/1")
            try await hold("what is typed there arrives whole: \(says())") { says().first == "hello nj/1" }
            try await hold("and does nothing else") { others(than: main).isEmpty && sheet() == nil && pane.keyboard == .page }
            await press("<tab>")
            try await hold("Tab goes on to the page's own link: \(says())") { says().last == "A!" && pane.keyboard == .page }
            await press("<esc>")
            try await hold("Escape gives the keyboard back") { commands() }
            guard let window = pane.window else { throw SelfTestFailure("the page is in no window") }
            await click(in: window, at: pane.convert(NSPoint(x: pane.bounds.midX, y: pane.bounds.midY), to: nil))
            try await hold("a press on the page is a hand's, and gives it the keyboard") { pane.keyboard == .page }
            await press("<esc>")
            try await hold("which Escape takes again") { commands() }
            await press("jjj")
            try await hold("to the keys that scroll, now the page: \(says())") { place() == 180 }
            await press("G")
            try await hold("down to its end: \(says())") { (place() ?? 0) > 5000 }
            await press("gg")
            try await hold("and up to its top: \(says())") { place() == 0 }
            await press("<c-a-m>")
            try await hold("a page has no model to choose") {
                commands() && main.window.map { KeyLayer.shared.popover(over: $0) == nil } == true
            }
            await press(":")
            try await hold("the command line opens with what the app does: \(sheet()?.reading.rows ?? 0)") {
                (sheet()?.reading.rows ?? 0) > 60
            }
            await press("<esc>")
            try await hold("and Escape puts it away again") { sheet() == nil && commands() }
            await press("<c-l>")
            try await hold("the address is asked for") { pane.keyboard == .address && pane.slot.isAsking }
            await press("<esc>")
            try await hold("and Escape goes back to the page") { !pane.slot.isAsking && commands() }
            await press("<c-l><cr>")
            try await hold("one that is given leaves the keyboard with the commands") { !pane.slot.isAsking && commands() }
            await press("<tab>")
            try await hold("Tab from there goes into the page, which is where that pane is typed into") { pane.keyboard == .page }
            await press("<esc>")
            try await aPageLeavesTheKeyboardAlone(main, pane)
            main.transcript.clearSlot()
            await press("<c-w>c")
            try await hold("and the pane closes as any other") { main.splitPanes.paneCount == 1 && main.keyContext() == .normal }
        }

        private static func aPageLeavesTheKeyboardAlone(_ main: MainWindowController, _ page: WebSlotView) async throws {
            await press("<c-w>w")
            let editor = main.transcript.composer.editor
            try await hold("the pane beside the page holds a chat") { main.transcript.page == nil && main.transcript.takesWords }
            await press("i")
            for word in ["half ", "a ", "sentence"] {
                await press(word)
                try? await Task.sleep(for: .milliseconds(450))
            }
            try await hold("what is typed for an agent stays with it: \(editor.text) · \(page.slot.pageTitle ?? "")") {
                editor.text == "half a sentence" && main.transcript.composer.editorHasFocus && page.keyboard == .commands
            }
            await press("<esc>dd<esc>")
            try await hold("and is thrown away again") { editor.text.isEmpty && main.keyContext() == .normal }
            await press("<c-w>w")
            try await hold("back at the page") { main.transcript.page === page }
        }

        /// Says in its title what its field holds, how far down it is and what has its keyboard, with a mark while
        /// it really is the page's.
        static let typedMarkup = """
            <title>-</title><body style="height:9000px"><input id="one" autofocus> <a href="about:blank">on</a>
            <script>
            const say = () => {
              document.title = [one.value || '-', Math.round(scrollY), document.activeElement.tagName + (document.hasFocus() ? '!' : '')].join('|')
            }
            one.addEventListener('input', say);
            ['scroll', 'focusin', 'focus', 'blur'].forEach((what) => addEventListener(what, say))
            setTimeout(say, 50)
            setInterval(() => { if (!document.hasFocus()) { one.blur(); one.focus({ preventScroll: true }) } }, 200)
            </script>
            """

        private static var typedPage: String {
            "data:text/html," + (typedMarkup.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
        }
    }
#endif
