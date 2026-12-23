#if DEBUG
    import AppKit

    /// One key as a hand would press it, for a drive and for a check. A script is what is typed, with
    /// `<esc>`, `<cr>`, `<tab>`, `<s-tab>`, `<c-w>`, `<a-m>` and `<d-n>` for the rest.
    struct KeyStroke {
        var code: UInt16
        var written: String
        var bare: String
        var flags: NSEvent.ModifierFlags = []
        /// Whether it is one of the keys that go by a name, which are the same on every keyboard.
        var isNamed = false

        @MainActor
        func event(in window: NSWindow, isUp: Bool = false) -> NSEvent? {
            isNamed ? real(in: window, isUp: isUp) : typed(in: window, isUp: isUp)
        }

        /// The key as the system itself makes it. A button keyed Escape or Return answers no other kind
        /// while words are being typed beside it.
        @MainActor
        private func real(in window: NSWindow, isUp: Bool) -> NSEvent? {
            guard let event = CGEvent(keyboardEventSource: Self.hand, virtualKey: code, keyDown: !isUp) else { return nil }
            event.flags.formUnion(CGEventFlags(rawValue: UInt64(flags.rawValue)))
            event.timestamp = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            CGEventField(rawValue: Self.windowField).map { event.setIntegerValueField($0, value: Int64(window.windowNumber)) }
            return NSEvent(cgEvent: event)
        }

        /// A source of its own leaves the clock of the Mac's real keyboard alone.
        @MainActor
        private static let hand = CGEventSource(stateID: .privateState)
        /// Where such an event says which window it is for.
        private static let windowField: UInt32 = 51

        @MainActor
        private func typed(in window: NSWindow, isUp: Bool) -> NSEvent? {
            NSEvent.keyEvent(
                with: isUp ? .keyUp : .keyDown, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: written, charactersIgnoringModifiers: bare, isARepeat: false, keyCode: code)
        }

        static func read(_ script: String) -> [KeyStroke] {
            var made: [KeyStroke] = []
            var rest = Substring(script)
            while let first = rest.first {
                if first == "<", let end = rest.firstIndex(of: ">"), let stroke = held(rest[rest.index(after: rest.startIndex)..<end]) {
                    made.append(stroke)
                    rest = rest[rest.index(after: end)...]
                } else {
                    made.append(plain(first))
                    rest = rest.dropFirst()
                }
            }
            return made
        }

        private static let named: [String: (code: UInt16, written: String)] = [
            "esc": (53, "\u{1b}"), "cr": (36, "\r"), "tab": (48, "\t"), "space": (49, " "), "bs": (51, "\u{7f}"),
            "left": (123, "\u{F702}"), "right": (124, "\u{F703}"), "down": (125, "\u{F701}"), "up": (126, "\u{F700}"),
            "home": (115, "\u{F729}"), "end": (119, "\u{F72B}"), "pageup": (116, "\u{F72C}"), "pagedown": (121, "\u{F72D}"),
            "lt": (43, "<"),
        ]

        private static let codes: [Character: UInt16] = Dictionary(
            uniqueKeysWithValues: zip(
                "asdfhgzxcv", [0, 1, 2, 3, 4, 5, 6, 7, 8, 9] as [UInt16]
            ).map { ($0, $1) } + zip("bqweryt123465=97-80]ou[ip", [
                11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35,
            ] as [UInt16]).map { ($0, $1) } + zip("lj'k;\\,/nm. `", [37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 49, 50] as [UInt16])
                .map { ($0, $1) })

        private static let shifted: [Character: Character] = [
            "!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "^": "6", "&": "7", "*": "8", "(": "9", ")": "0", "_": "-",
            "+": "=", "{": "[", "}": "]", ":": ";", "\"": "'", "|": "\\", "<": ",", ">": ".", "?": "/", "~": "`",
        ]

        private static func plain(_ letter: Character) -> KeyStroke {
            let base = shifted[letter] ?? Character(letter.lowercased())
            let isShifted = shifted[letter] != nil || letter.isUppercase
            return KeyStroke(
                code: codes[base] ?? 0, written: String(letter), bare: String(letter), flags: isShifted ? .shift : [])
        }

        private static func held(_ words: Substring) -> KeyStroke? {
            var flags: NSEvent.ModifierFlags = []
            var name = words
            while name.count > 2, name.dropFirst().first == "-" {
                switch name.first {
                case "c": flags.insert(.control)
                case "s": flags.insert(.shift)
                case "a": flags.insert(.option)
                case "d": flags.insert(.command)
                default: return nil
                }
                name = name.dropFirst(2)
            }
            if let known = named[name.lowercased()] {
                return KeyStroke(
                    code: known.code, written: known.written, bare: known.written, flags: flags, isNamed: name.lowercased() != "lt")
            }
            guard name.count == 1, let letter = name.first else { return nil }
            var stroke = plain(flags.contains(.shift) ? Character(letter.uppercased()) : letter)
            stroke.flags.formUnion(flags)
            if flags.contains(.control), let scalar = letter.lowercased().unicodeScalars.first, scalar.value >= 0x61 {
                stroke.written = Unicode.Scalar(scalar.value - 0x60).map(String.init) ?? stroke.written
            }
            return stroke
        }
    }
#endif
