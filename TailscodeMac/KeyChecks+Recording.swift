#if DEBUG
    import AppKit
    import TailscodeCore

    extension KeyChecks {
        /// A shortcut is changed with no pointer at hand. What is pressed is written down, Return adds it, Tab
        /// goes on to the rest of the sheet without being written down itself, which is then worked like any
        /// other, and Escape closes it.
        static func aShortcutIsChangedByKeyAlone(_ main: MainWindowController) async throws {
            let id = "chat.new", extra = "ctrl+alt+n"
            let known = ShortcutSet.configDirectoryOverride
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tailscode-keys-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            ShortcutSet.configDirectoryOverride = folder
            defer {
                ShortcutSet.configDirectoryOverride = known
                try? FileManager.default.removeItem(at: folder)
                main.reloadShortcuts()
            }
            main.openSurface(named: "preferences:keyboard")
            await everythingHasOpened()
            main.preferencesWindow?.changeShortcut(id)
            guard let sheet = main.preferencesWindow?.captureSheet else { throw SelfTestFailure("no sheet to change a shortcut in") }
            let window = sheet.window
            func records() -> Bool { NSApp.keyWindow === window && sheet.isHearing && window.firstResponder is KeyWell }
            func has(_ key: String) -> Bool { ShortcutBindings.load().keys(for: id).contains(key) }
            func walked() -> String? { KeyLayer.shared.walked(in: window)?.words }
            try await hold("the sheet listens as soon as it is up") { records() }
            await press("<c-a-n>")
            try await hold("a key pressed is written down") { sheet.captured.count == 1 && sheet.verdict.canAdd }
            try await hold("and both ways out of the sheet say their keys: \(buttonKeys(in: window))") {
                buttonKeys(in: window) == [Localized.text("Add key"): "<cr>", Localized.text("Done"): "<esc>"]
            }
            await press("<cr>")
            try await hold("Return adds it and the sheet listens on") { has(extra) && sheet.captured.isEmpty && records() }
            await press("<cr>")
            try await hold("with nothing pressed Return is a key like any other") { sheet.captured.map(\.keyval) == [Keymap.enter] }
            await press("<bs>")
            try await hold("which Backspace takes back") { sheet.captured.isEmpty && records() }
            await press("<tab>")
            try await hold("Tab goes on to the sheet's controls") { sheet.captured.isEmpty && !records() && walked() != nil }
            await press("s")
            try await hold("where letters come up as in every window") { KeyLayer.shared.isHinting }
            await press("<esc>")
            for _ in 0..<12 where !records() { await press("<tab>") }
            try await hold("and Tab comes round to where the keys are pressed") { records() && sheet.captured.isEmpty }
            await press("<s-tab>")
            try await hold("one back from there is the key that was added") { walked() == Localized.text("Remove this key") }
            await press("<space>")
            try await hold("which Space takes away again") { !has(extra) && records() }
            await press("<esc>")
            try await hold("Escape closes the sheet") { window.sheetParent == nil && !sheet.isHearing }
            await press("<esc>")
            try await hold("and then Settings") { NSApp.keyWindow === main.window }
        }

        /// The keys the enabled buttons of a window say they answer to now, by what each reads.
        private static func buttonKeys(in window: NSWindow) -> [String: String] {
            guard let root = KeyFinder.root(of: window) else { return [:] }
            let buttons = KeyedButtons.find(in: root).filter(\.isEnabled)
            buttons.forEach(KeyedButtons.name)
            return buttons.reduce(into: [:]) { found, button in
                guard KeyedButtons.cap(on: button) != nil else { return }
                found[button.title] = button.keyEquivalent == "\r" ? "<cr>" : "<esc>"
            }
        }
    }
#endif
