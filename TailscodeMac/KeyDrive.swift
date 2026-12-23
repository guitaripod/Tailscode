#if DEBUG
    import AppKit
    import TailscodeCore

    /// The drive verbs that work the app by its keys, and say what the keys' own layer made of it:
    ///
    /// - `keys=<text>` presses each letter of it, with `<esc>`, `<cr>`, `<tab>`, `<s-tab>`, `<c-w>`, `<a-m>`
    ///   and `<d-n>` for the rest, as real key events through the application's own queue
    /// - `pick=<words>` puts letters up and presses those of the first thing called something like that;
    ///   `menu=<words>` the same with Shift on the last of them
    /// - `hints` prints the letters that are up and what each of them stands for; `caps[=on|off]` the keys
    ///   every window wears, where each stands and how much of what it covers is words
    /// - `stops` names what Tab comes to in the window with the keyboard, in order; `round` presses Tab until
    ///   it has gone all the way round and says what it came to and what it never did
    /// - `where=<title>` says where a button is, how much of it shows, and what it stands in
    /// - `keyaudit` names whatever a pointer can press and the letters would miss, window by window
    /// - `chain` names who is asked about a key in turn, from what has the keyboard on
    /// - `keystate` says where the keyboard is; `keysheet` what the sheet or the `:` line shows
    /// - `snap=<path>` photographs the display a `--shot-live` run stands on, as often as it is asked;
    ///   `menushot=<path>` does once the next native menu is up, and puts the menu away again
    @MainActor
    enum KeyDrive {
        private static var ear: MenuEar?

        /// Whether the verb was one of these.
        static func run(_ verb: String, _ argument: String, main: MainWindowController?) -> Bool {
            LiveKeys.settle()
            switch verb {
            case "keys":
                LiveKeys.begin()
                press(argument)
            case "pick", "menu": pick(argument, menu: verb == "menu")
            case "hints":
                for hint in KeyLayer.shared.readout {
                    let frame = hint.target.frame
                    say(
                        String(
                            format: "HINT %@ %@ | %@ %.0f,%.0f %.0fx%.0f", hint.label, String(hint.words.prefix(60)),
                            hint.target.view.map { String(describing: type(of: $0)) } ?? "-", frame.minX, frame.minY,
                            frame.width, frame.height))
                }
                say("HINTS \(KeyLayer.shared.readout.count)")
            case "caps":
                if !argument.isEmpty { KeyLayer.shared.showCaps(argument == "on") }
                if KeyLayer.shared.showsCaps { readCaps() } else { say("CAPS off") }
            case "keyaudit": audit()
            case "where": locate(argument)
            case "round":
                goRound()
            case "stops":
                guard let window = NSApp.keyWindow.map(KeyLayer.shared.surface(over:)) else { return true }
                let stops = KeyFinder.stops(in: window, isMenu: KeyLayer.shared.popover(in: window) != nil)
                say("STOPS “\(name(window))” " + stops.map { "[\($0.words.prefix(28))]" }.joined(separator: " "))
            case "keystate":
                LiveKeys.begin()
                say(state(main))
            case "chain":
                var chain: [String] = []
                var each: NSResponder? = NSApp.keyWindow?.firstResponder
                while let one = each, chain.count < 20 {
                    chain.append(String(describing: type(of: one)))
                    each = one.nextResponder
                }
                say("CHAIN " + chain.joined(separator: " > "))
            case "keysheet":
                let sheet = (main?.cheatsheet as? KeySheetPanel)?.reading
                say(sheet.map { "KEYSHEET rows=\($0.rows) chosen=\($0.chosen ?? "-") columns=\($0.columns)" } ?? "KEYSHEET down")
            case "snap":
                LiveShot.snap(to: argument)
                say("SNAP \(argument)")
            case "menushot":
                ear?.rest()
                ear = MenuEar(stays: 0.6) {
                    LiveShot.snap(to: argument)
                    say("MENU " + (ear?.rows.joined(separator: " | ") ?? ""))
                    ear?.rest()
                }
            default: return false
            }
            return true
        }

        /// Every window there is, panels and popovers among them, the one with the keyboard first.
        private static func windows() -> [NSWindow] {
            let there = NSApp.windows.filter { $0.isVisible && $0.contentView != nil && !LiveShot.isBackdrop($0) }
            return there.filter { $0 === NSApp.keyWindow } + there.filter { $0 !== NSApp.keyWindow }
        }

        private static func audit() {
            for window in windows() {
                let finding = KeyAudit.look(at: window)
                say("KEYAUDIT “\(name(window))” answering=\(finding.answering) missed=\(finding.misses.count)")
                for miss in finding.misses { say("KEYMISS \(miss) under \(under(miss, in: window))") }
                for each in finding.nameless { say("KEYNAMELESS \(each)") }
                for each in finding.covered { say("KEYCOVERED \(each) by \(under(each, in: window))") }
            }
        }

        /// What a click in the middle of it lands on, and what that stands in.
        private static func under(_ miss: KeyAudit.Miss, in window: NSWindow) -> String {
            var chain: [String] = []
            var hit = KeyFinder.root(of: window)?.hitTest(NSPoint(x: miss.frame.midX, y: miss.frame.midY))
            while let view = hit, chain.count < 5 {
                chain.append(String(describing: type(of: view)))
                hit = view.superview
            }
            return chain.joined(separator: " < ")
        }

        private static func locate(_ title: String) {
            func look(_ view: NSView) {
                if (view as? NSButton)?.title == title {
                    var chain: [String] = []
                    var each: NSView? = view
                    while let current = each, chain.count < 9 {
                        let at = current.frame
                        chain.append(
                            String(
                                format: "%@ %.0f,%.0f %.0fx%.0f%@", String(describing: type(of: current)), at.minX, at.minY,
                                at.width, at.height, current.isHidden ? " hidden" : ""))
                        each = current.superview
                    }
                    say("WHERE \(title) shows \(view.visibleRect) of \(view.bounds) in \(chain.joined(separator: " < "))")
                }
                view.subviews.forEach(look)
            }
            windows().compactMap(KeyFinder.root).forEach(look)
        }

        /// What Tab came to in a window, by name, and what it never did.
        struct Round {
            let stops: Int
            let seen: [String]
            let missed: [String]
        }

        /// Tab, pressed until the keyboard is back on something it was on before, with Control where the
        /// window has a use of its own for Tab. Nothing where what has the keyboard goes round by itself.
        static func round(_ window: NSWindow) -> Round? {
            let stops = KeyFinder.stops(in: window, isMenu: KeyLayer.shared.popover(in: window) != nil)
            guard !KeyLayer.usesTab(window, past: true) else { return nil }
            func tab() -> KeyChord? {
                KeyChord.canonical(keyval: Keymap.tab, state: KeyLayer.usesTab(window) ? KeyChord.controlMask : 0)
            }
            var seen: [String] = []
            var places: Set<String> = []
            var views: Set<ObjectIdentifier> = []
            for _ in 0..<(stops.count + 2) {
                guard let tab = tab(), KeyLayer.shared.walks(tab, in: window), let view = KeyLayer.shared.walk?.view ?? KeyLayer.holder(in: window),
                    places.insert("\(ObjectIdentifier(view)) \(KeyLayer.shared.walk?.part ?? .zero)").inserted
                else { break }
                views.insert(ObjectIdentifier(view))
                seen.append(KeyLayer.shared.walked(in: window)?.words ?? KeyTarget.words(of: view))
            }
            let missed = stops.filter { stop in stop.view.map { !views.contains(ObjectIdentifier($0)) } ?? false }
            return Round(
                stops: stops.count, seen: seen,
                missed: missed.map { "\($0.words.prefix(48)) \($0.view.map { String(describing: type(of: $0)) } ?? "-")" })
        }

        private static func goRound() {
            guard let window = NSApp.keyWindow.map(KeyLayer.shared.surface(over:)) else { return }
            guard let round = round(window) else { return say("ROUND “\(name(window))” goes round by itself") }
            say(
                "ROUND “\(name(window))” stops=\(round.stops) came to \(round.seen.count): "
                    + round.seen.map { "[\($0.prefix(24))]" }.joined(separator: " "))
            for each in round.missed { say("ROUNDMISS \(each)") }
        }

        private static func pick(_ words: String, menu: Bool) {
            LiveKeys.begin()
            let layer = KeyLayer.shared
            guard let window = NSApp.keyWindow else { return say("PICK no window") }
            if !layer.isHinting { layer.begin(in: window) }
            guard let found = layer.readout.first(where: { $0.words.localizedCaseInsensitiveContains(words) }) else {
                return say("PICK nothing called \(words)")
            }
            say("PICK \(found.label) \(found.words.prefix(60))")
            press(menu ? found.label.dropLast() + found.label.suffix(1).uppercased() : found.label)
        }

        private static func readCaps() {
            for window in windows() {
                let start = ProcessInfo.processInfo.systemUptime
                let worn = KeyLayer.shared.worn(in: window)
                let found = ProcessInfo.processInfo.systemUptime
                let standing = KeyLayer.shared.standing(in: window)
                let laid = ProcessInfo.processInfo.systemUptime
                say(
                    String(
                        format: "CAPS “%@” %d worn, %d drawn, found in %.2f ms, laid in %.2f ms", name(window), worn.count,
                        standing.count, (found - start) * 1000, (laid - found) * 1000))
                for cap in standing {
                    say(
                        String(
                            format: "CAP %@ %@ on %.0f,%.0f %.0fx%.0f at %.0f,%.0f covers %.0f%%", cap.worn.cap, cap.worn.id,
                            cap.worn.frame.x, cap.worn.frame.y, cap.worn.frame.width, cap.worn.frame.height, cap.spot.x,
                            cap.spot.y, cap.covered * 100))
                }
            }
        }

        private static func state(_ main: MainWindowController?) -> String {
            let places = windows().map { window in
                let first = window.firstResponder
                let holder = [first.map { String(describing: type(of: $0)) }, (first as? NSText).map { "“\($0.string.prefix(40))”" }]
                    .compactMap { $0 }.joined(separator: " ")
                return "\(name(window)): \(holder)\(window.isKeyWindow ? " *" : "")"
            }
            let layer = KeyLayer.shared
            let last = NSApp.currentEvent?.type == .keyDown || NSApp.currentEvent?.type == .keyUp ? NSApp.currentEvent?.window : nil
            return "KEYSTATE last=\(last.map(name) ?? "-") hinting=\(layer.isHinting) caps=\(layer.showsCaps) context=\(main.map { "\($0.keyContext())" } ?? "-") "
                + "focus=\(main.map { "\($0.focused)" } ?? "-") front=\(NSApp.keyWindow.map(name) ?? "-")\(ring) | "
                + places.joined(separator: " | ")
        }

        /// What the walk by Tab and the arrows stands on.
        private static var ring: String {
            guard let window = KeyLayer.shared.walk?.window else { return "" }
            return " on=“\(KeyLayer.shared.walked(in: window)?.words.prefix(40) ?? "gone")”"
        }

        private static func name(_ window: NSWindow) -> String {
            window.title.isEmpty ? String(describing: type(of: window)) : window.title
        }

        private static func press(_ script: String) {
            if LiveKeys.isReal { return pressForReal(script) }
            for stroke in KeyStroke.read(script) {
                guard let window = NSApp.keyWindow ?? windows().first, let event = stroke.event(in: window) else { continue }
                NSApp.postEvent(event, atStart: false)
            }
            say("KEYS \(script)")
        }

        /// The same keys by way of the system, which decides itself which window each is for. They reach
        /// this process and no other. What a key held with Control writes is left to the system too.
        private static func pressForReal(_ script: String) {
            let source = CGEventSource(stateID: .privateState)
            for stroke in KeyStroke.read(script) {
                for isDown in [true, false] {
                    guard let event = CGEvent(keyboardEventSource: source, virtualKey: stroke.code, keyDown: isDown) else { continue }
                    event.flags = CGEventFlags(rawValue: UInt64(stroke.flags.rawValue))
                    if !stroke.flags.contains(.control) {
                        let written = Array(stroke.written.utf16)
                        event.keyboardSetUnicodeString(stringLength: written.count, unicodeString: written)
                    }
                    event.postToPid(getpid())
                }
            }
            say("KEYS \(script)")
        }

        private static func say(_ line: String) {
            FileHandle.standardOutput.write(Data((line + "\n").utf8))
        }
    }
#endif
