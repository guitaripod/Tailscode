#if DEBUG
    import AppKit
    import TailscodeCore

    extension KeyChecks {
        /// Every surface a person can open, by the names `--open` takes, each put away by Escape again.
        private static let surfaces = [
            "preferences:general", "preferences:servers", "preferences:appearance", "preferences:conversation",
            "preferences:clean", "preferences:notifications", "preferences:power", "preferences:controller", "preferences:accounts",
            "preferences:keyboard", "preferences:yourModel", "preferences:advanced", "updates", "analytics", "usage", "journal:written", "journal:week", "journal:off",
            "masters", "master", "master-task", "master-editor",
            "scheduled", "schedule", "ask-later", "machine-agents", "agent", "newchat", "newchat:browse", "phone-code",
            "commands", "models", "dial", "party", "git:strata", "filter-panel", "clock-glance", "clock-sheet",
            "share", "studio", "studio:done", "forge", "forge:done", "viewer", "delegate", "cheatsheet", "quickask", "colosseum", "colosseum-style",
        ]

        /// What a person meets in the chats' own window, which nothing puts away.
        private static let standing = ["question", "shipped", "draw"]

        private static var board: DesignBoardWindowController?

        /// The questions every window puts the same way and the board, which no name opens.
        private static let questions: [(name: String, ask: @MainActor (NSWindow) -> Void)] = [
            ("a prompt", {
                MacDialogs.prompt(on: $0, title: "Name", placeholder: "Name", initial: "Old", confirmLabel: "Rename") { _ in }
            }),
            ("a confirm", { MacDialogs.confirm(on: $0, title: "Sure?", body: "It goes.", confirmLabel: "Go") {} }),
            ("a harmless confirm", {
                MacDialogs.confirm(on: $0, title: "Sure?", body: "It stays.", confirmLabel: "Go", destructive: false) {}
            }),
            ("a design", { MacDialogs.designPreflight(on: $0) { _ in } }),
            ("a board of designs", { _ in
                board = boardOfDesigns()
                board?.present()
            }),
            ("a compaction", {
                MacDialogs.compactPreflight(on: $0, facts: CompactPreflight.make(messageCount: 12, lastCompaction: nil)) { _ in }
            }),
        ]

        /// Goes through all of them whatever it finds, so one run says everything there is to put right.
        static func everyWindowIsWorkedByKey(_ main: MainWindowController) async throws -> String {
            var seen = (windows: 0, controls: 0)
            var faults: [String] = []
            func hearFaults(of surface: String, _ check: () async throws -> Void) async {
                step(surface)
                do { try await check() } catch {
                    faults.append("\(surface): \(error)")
                    step("fault in \(surface): \(error)")
                }
            }
            await hearFaults(of: "the chats") { try look(main.window ?? NSWindow(), &seen) }
            for surface in surfaces {
                await hearFaults(of: surface) {
                    main.openSurface(named: surface)
                    try await isWorkedByKey(main, &seen)
                }
                await putAwayWhatIsLeft(main)
            }
            for question in questions {
                await hearFaults(of: question.name) {
                    question.ask(main.window ?? NSWindow())
                    try await isWorkedByKey(main, &seen)
                }
                await putAwayWhatIsLeft(main)
            }
            for surface in standing {
                await hearFaults(of: surface) {
                    main.openSurface(named: surface)
                    try? await Task.sleep(for: .milliseconds(600))
                    try look(main.window ?? NSWindow(), &seen)
                }
            }
            guard faults.isEmpty else { throw SelfTestFailure(faults.joined(separator: "\nKEYS_FAULT ")) }
            return " in \(seen.windows) of them with \(seen.controls) controls, \(pressed.count) buttons pressed by the key they"
                + " wear, Return kept to what it stands on in \(stoodOn) and words left by Escape in \(wordsLeft)"
        }

        /// Everything in a window has letters and says what it is.
        static func look(_ window: NSWindow, _ seen: inout (windows: Int, controls: Int)) throws {
            window.contentView?.layoutSubtreeIfNeeded()
            let finding = KeyAudit.look(at: window)
            guard finding.misses.isEmpty else {
                throw SelfTestFailure("a pointer presses what no letter does: \(finding.misses.prefix(3))")
            }
            guard finding.nameless.isEmpty else {
                throw SelfTestFailure("something to press says nothing of what it is: \(finding.nameless.prefix(3))")
            }
            seen.windows += 1
            seen.controls += finding.answering
        }

        private static func isWorkedByKey(
            _ main: MainWindowController, _ seen: inout (windows: Int, controls: Int)
        ) async throws {
            try await hold("it comes up") { !others(than: main).isEmpty || main.isCovered }
            await everythingHasOpened()
            for window in others(than: main) { try look(window, &seen) }
            if main.isCovered, let window = main.window { try look(window, &seen) }
            if let round = NSApp.keyWindow.map(KeyLayer.shared.surface(over:)).flatMap(KeyDrive.round), round.stops > 0 {
                guard round.missed.isEmpty else { throw SelfTestFailure("Tab never comes to \(round.missed.prefix(4))") }
            }
            try await lettersComeUp()
            try await whatClosesSaysSo(main)
            try await keysOnButtonsAreTrue()
            try await wordsAreLeftFirst(main)
            standSomewhereElse(main)
            try await escapes(main)
        }

        /// Puts a fault's window away whatever it takes, so the next surface is looked at by itself. One closed
        /// from outside is kept from being let go of as well, which whoever opened it still means to do.
        private static func putAwayWhatIsLeft(_ main: MainWindowController) async {
            KeyLayer.shared.leave()
            for _ in 0..<4 where main.isCovered {
                SheetStack.shared.keyOwner?.dismiss()
                try? await Task.sleep(for: .milliseconds(400))
            }
            for window in others(than: main) {
                window.sheetParent?.endSheet(window)
                window.isReleasedWhenClosed = false
                window.close()
            }
            main.window?.makeKeyAndOrderFront(nil)
            LiveKeys.settle()
        }

        /// The key that asks for letters brings them wherever the keyboard is in a window: the plain one
        /// unless words are being typed or every letter is the question's, as in a quick ask, and the held
        /// one always.
        private static func lettersComeUp() async throws {
            guard let window = NSApp.keyWindow else { throw SelfTestFailure("no window has the keyboard") }
            let isForWords = KeyLayer.types(in: window.keyboardHolder) || window is QuickAskPanel
            for key in isForWords ? ["<c-s-s>"] : ["s", "<c-s-s>"] {
                await press(key)
                try await hold("\(key) puts letters up") { KeyLayer.shared.isHinting }
                await press("<esc>")
                try await hold("and Escape takes only them away") { !KeyLayer.shared.isHinting && window.isVisible }
            }
        }

        /// What puts a window away shows the key that does. While that key is about something smaller nothing
        /// shows it, and pressing it leaves the window standing with its way out named.
        private static func whatClosesSaysSo(_ main: MainWindowController) async throws {
            func standing() -> Int { others(than: main).count + (main.isCovered ? 1 : 0) }
            let silent = silentWaysOut()
            guard !silent.isEmpty else { return }
            let (place, before) = (whereTheKeyboardIs, standing())
            await press("<esc>")
            try? await Task.sleep(for: .milliseconds(700))
            guard standing() == before, silentWaysOut().isEmpty else {
                throw SelfTestFailure("nothing on \(silent) says that Escape closes, from \(place)")
            }
        }

        /// The buttons that put the window with the keyboard away and do not say that Escape does it.
        private static func silentWaysOut() -> [String] {
            guard let window = NSApp.keyWindow?.keyboardHolder, !KeyLayer.escapeLeavesWords(in: window),
                let overlay = KeyOverlay.over(window), let root = KeyFinder.root(of: window)
            else { return [] }
            let ways = [Localized.text("Done"), Localized.text("Close"), Localized.text("Cancel")]
            func closing(in view: NSView) -> [NSButton] {
                guard !view.isHidden else { return [] }
                if let button = view as? NSButton {
                    return ways.contains(button.title) && button.isEnabled && !button.seenRect.isEmpty ? [button] : []
                }
                return view.subviews.flatMap(closing)
            }
            let escape = KeySpec.parse("escape")?.chords.first?.display
            let worn = KeyLayer.shared.worn(in: window).filter { $0.cap == escape }.map(\.frame)
            let sheet = SheetStack.shared.keyOwner?.sheet
            return closing(in: sheet.flatMap { $0.host === window ? $0 : nil } ?? root).filter {
                !worn.contains(overlay.place($0.convert($0.seenRect, to: nil)))
            }.map(\.title)
        }

        /// What stands where a button's own target did, and hears the press instead of it.
        @MainActor
        private final class PressEar: NSObject {
            private let control: NSControl
            private let target: AnyObject?
            private let action: Selector?
            private let value: Int
            private(set) var hasHeard = false

            init(on control: NSControl) {
                self.control = control
                target = control.target
                action = control.action
                value = control.integerValue
                super.init()
                control.target = self
                control.action = #selector(hear)
            }

            @objc private func hear() { hasHeard = true }

            func rest() {
                control.target = target
                control.action = action
                control.integerValue = value
            }
        }

        /// A key that a dialog's button wears presses that button and nothing else, with the keyboard where
        /// the dialog put it and with it in each of its fields.
        private static func keysOnButtonsAreTrue() async throws {
            guard let window = NSApp.keyWindow?.keyboardHolder, let root = KeyFinder.root(of: window) else { return }
            try await pressWhatIsWorn(in: root)
            try await returnIsForWhatIsStoodOn(in: window, root)
            try await nothingElsePromisesItsKeys(in: window)
            let fields = KeyFinder.stops(in: window, isMenu: false).compactMap { $0.view as? NSTextField }.filter(\.isEditable)
            for field in fields.prefix(4) where window.makeFirstResponder(field) { try await pressWhatIsWorn(in: root) }
        }

        /// Return presses what Tab stands on, though the window has a button of its own for that key.
        private static func returnIsForWhatIsStoodOn(in window: NSWindow, _ root: NSView) async throws {
            let layer = KeyLayer.shared
            func isUsual(_ button: NSButton) -> Bool {
                button.keyEquivalent == "\r" && button.keyEquivalentModifierMask.isDisjoint(with: [.command, .control, .option])
            }
            guard let usual = KeyedButtons.find(in: root).first(where: { isUsual($0) && $0.isEnabled && !$0.seenRect.isEmpty })
            else { return }
            var other: NSControl?
            for _ in KeyFinder.stops(in: window, isMenu: false) where other == nil {
                await press("<tab>")
                other = (layer.walk?.view as? NSControl).flatMap { $0 !== usual && $0.isEnabled && isPressedPlainly($0) ? $0 : nil }
            }
            guard let other else { return }
            let mine = PressEar(on: other), its = PressEar(on: usual)
            await press("<cr>")
            its.rest()
            mine.rest()
            guard mine.hasHeard, !its.hasHeard else {
                throw SelfTestFailure("Return from \(whereTheKeyboardIs) is for “\(usual.title)”, not what it stands on")
            }
            stoodOn += 1
        }

        /// While Tab stands on something, Return and Space press that and the arrows leave it, so no other control
        /// in the window says that one of them is its own.
        private static func nothingElsePromisesItsKeys(in window: NSWindow) async throws {
            let layer = KeyLayer.shared
            for _ in 0..<3 {
                await press("<tab>")
                guard let stood = layer.walk?.view, layer.walk?.window === window, !KeyLayer.types(in: window),
                    let overlay = KeyOverlay.over(window)
                else { continue }
                let here = overlay.place(stood.convert(stood.seenRect, to: nil))
                let taken = Set(["enter", "space", "left", "right", "up", "down"].compactMap { KeySpec.parse($0)?.chords.first?.display })
                let untrue = layer.worn(in: window).filter { taken.contains($0.cap) && $0.frame != here }
                guard untrue.isEmpty else {
                    throw SelfTestFailure("with the keyboard on \(whereTheKeyboardIs), \(untrue.map(\.cap)) is promised elsewhere")
                }
            }
        }

        /// In how many windows Return pressed what the keyboard stood on over the window's own button.
        private(set) static var stoodOn = 0

        private static func isPressedPlainly(_ control: NSControl) -> Bool {
            control is NSSwitch || control is NSButton && !(control is NSPopUpButton)
        }

        private static func pressWhatIsWorn(in root: NSView) async throws {
            let buttons = KeyedButtons.find(in: root)
            buttons.forEach(KeyedButtons.name)
            for button in buttons {
                guard button.keyManners?.tag == .equivalent, button.isEnabled, !button.seenRect.isEmpty,
                    let cap = KeyedButtons.cap(on: button), let key = stroke(for: button)
                else { continue }
                let place = whereTheKeyboardIs
                let ear = PressEar(on: button)
                await press(key)
                ear.rest()
                guard ear.hasHeard else {
                    throw SelfTestFailure("“\(button.title)” wears \(cap), which does not press it from \(place)")
                }
                pressed.append("\(cap) \(button.title)")
            }
        }

        /// Which buttons were pressed by the key they wear, for whoever reads the notes.
        private(set) static var pressed: [String] = []

        private static func stroke(for button: NSButton) -> String? {
            let held = button.keyEquivalentModifierMask.contains(.command) ? "d-" : ""
            switch button.keyEquivalent {
            case "\r": return "<\(held)cr>"
            case "\u{1b}": return "<esc>"
            case let letter where letter.count == 1 && !held.isEmpty: return "<\(held)\(letter)>"
            default: return nil
            }
        }

        /// Escape among words that were typed is about the words: the keyboard leaves them, and the window
        /// they are in stands as it stood. A search field's words are nobody's loss, so what is picked from
        /// by typing goes at once, as a question the system puts together does.
        private static func wordsAreLeftFirst(_ main: MainWindowController) async throws {
            let layer = KeyLayer.shared
            guard let window = NSApp.keyWindow?.keyboardHolder, window !== main.window, !(window is QuickAskPanel),
                layer.popover(in: window) == nil, layer.popover(over: window) == nil,
                let field = KeyFinder.stops(in: window, isMenu: false).compactMap({ $0.view as? NSTextField }).first(where: keepsWords)
            else { return }
            func standAfterTheWords() {
                window.makeFirstResponder(field)
                guard let writes = window.firstResponder as? NSTextView else { return }
                writes.setSelectedRange(NSRange(location: writes.string.utf16.count, length: 0))
            }
            standAfterTheWords()
            await press("x")
            guard KeyLayer.escapeLeavesWords(in: window) else { return }
            await press("<esc>")
            try await hold("Escape among words leaves only them") { window.isVisible && !KeyLayer.types(in: window) }
            standAfterTheWords()
            await press("<bs>")
            window.makeFirstResponder(nil)
            wordsLeft += 1
        }

        /// Escape is asked for from wherever the keyboard can be, so it is not left where the window itself
        /// has it: it goes to a list where there is one, and else to a field.
        private static func standSomewhereElse(_ main: MainWindowController) {
            guard let window = NSApp.keyWindow?.keyboardHolder, window !== main.window, !(window is QuickAskPanel),
                KeyLayer.shared.popover(in: window) == nil
            else { return }
            let views = KeyFinder.stops(in: window, isMenu: false).compactMap(\.view)
            let place = views.first { $0 is NSTableView } ?? views.first { ($0 as? NSTextField)?.isEditable == true }
            place.map { _ = window.makeFirstResponder($0) }
        }

        /// In how many windows words were typed and left, for whoever reads the notes.
        private(set) static var wordsLeft = 0

        private static func keepsWords(_ field: NSTextField) -> Bool {
            field.isEditable && !(field is NSSearchField) && !field.isHiddenOrHasHiddenAncestor
        }

        /// Some things open a second one over themselves a moment later, so a window is looked at once
        /// nothing has come or gone for a while.
        static func everythingHasOpened() async {
            var before: [ObjectIdentifier] = []
            var stillFor = 0
            for _ in 0..<60 where stillFor < 9 {
                try? await Task.sleep(for: .milliseconds(50))
                let now = NSApp.windows.filter(\.isVisible).map(ObjectIdentifier.init)
                stillFor = now == before ? stillFor + 1 : 0
                before = now
            }
            LiveKeys.settle()
        }

        /// Escape, as often as there are steps to take back, and the keyboard is the chats' again.
        private static func escapes(_ main: MainWindowController) async throws {
            func isGone() -> Bool { others(than: main).isEmpty && !main.isCovered }
            for _ in 0..<6 where !isGone() {
                await press("<esc>")
                let deadline = ContinuousClock.now.advanced(by: .milliseconds(700))
                while !isGone(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(20)) }
            }
            let left = others(than: main).map { $0.title.isEmpty ? String(describing: type(of: $0)) : $0.title }
            try await hold("Escape puts it away, and left \(left) \(main.isCovered ? "over the chats" : "")", within: 1) { isGone() }
            LiveKeys.settle()
            try await hold("and the keyboard is the chats' again", within: 2) {
                NSApp.keyWindow === main.window && main.window?.keyboardHolder === main.window
            }
        }
    }
#endif
