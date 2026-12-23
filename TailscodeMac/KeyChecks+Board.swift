#if DEBUG
    import AppKit
    import TailscodeCore

    extension KeyChecks {
        /// A board of designs is walked, scrolled, built from and left by key, and the mock on it is a page: while the
        /// keyboard is in it every key is the mock's, until Escape hands the keyboard back to the board.
        static func aBoardIsPickedFromByKey() async throws {
            let board = boardOfDesigns(showing: typedMarkup)
            defer { board.close() }
            board.present()
            guard let window = board.window else { throw SelfTestFailure("no window for a board") }
            func page() -> PageView? { PageView.shown(in: window.contentView) }
            func says() -> [String] { page()?.title?.components(separatedBy: "|") ?? [] }
            func caps() -> [String] {
                window.contentView.map(KeyedButtons.find)?.forEach(KeyedButtons.name)
                return KeyLayer.shared.worn(in: window).map(\.cap)
            }
            func builds() -> String? {
                window.contentView.flatMap { KeyedButtons.find(in: $0).first { $0.keyEquivalent == "\r" }?.title }
            }
            func commands() -> Bool { NSApp.keyWindow === window && !KeyLayer.types(in: window) }
            try await hold("the board comes up with its first mock: \(says())", within: 30) {
                commands() && builds() == "Build A" && says().dropFirst().first == "0"
            }
            for (key, letter) in [("l", "B"), ("<right>", "C"), ("l", "A"), ("h", "C"), ("<left>", "B"), ("1", "A"), ("3", "C"), ("7", "C")] {
                await press(key)
                try await hold("\(key) shows \(letter): \(builds() ?? "nothing")") { builds() == "Build \(letter)" && commands() }
            }
            try await hold("every design says its key and so does building one: \(caps())") {
                Set(["1", "2", "3", "↩"]).isSubset(of: caps())
            }
            try await hold("the mock is there: \(says())", within: 30) { says().dropFirst().first == "0" }
            await press("jjj")
            try await hold("the keys that scroll a conversation move the mock: \(says())") { says().dropFirst().first == "180" }
            let mock = page(), narrow = mock?.frame.width ?? 0
            await press("n")
            window.contentView?.layoutSubtreeIfNeeded()
            try await hold("n gives the notes' room to the mock: \(narrow) \(mock?.frame.width ?? 0)") {
                (mock?.frame.width ?? 0) > narrow + 200
            }
            await press("n")
            window.contentView?.layoutSubtreeIfNeeded()
            try await hold("and back to them, with the mock where it was read to: \(says())") {
                page() === mock && mock?.frame.width == narrow && says().dropFirst().first == "180"
            }

            await press("i")
            try await hold("i goes into the mock: \(says())") { window.firstResponder === mock && says().last?.hasSuffix("!") == true }
            await press("hl1n<cr>s")
            try await hold("where every key is the mock's: \(says())") { says().first == "hl1ns" && builds() == "Build C" }
            try await hold("used there or not") { window.attachedSheet == nil && !KeyLayer.shared.isHinting }
            try await hold("and none is promised to the board: \(caps())") { caps().isEmpty }
            await press("<esc>")
            try await hold("Escape hands the keyboard back") { window.isVisible && commands() && !caps().isEmpty }

            await press("i")
            try await hold("i goes into it again: \(says())") { window.firstResponder === mock && says().last == "INPUT!" }
            for (key, back) in [("<tab>", "<s-tab>"), ("<s-tab>", "<tab>")] {
                for _ in 0..<3 where window.firstResponder === mock {
                    await press(key)
                    try? await Task.sleep(for: .milliseconds(300))
                }
                try await hold("\(key) past the mock's own goes on among the board's: \(says())") {
                    commands() && KeyLayer.shared.walk.map { $0.window === window && $0.view !== mock } == true
                }
                await press(back)
                try await hold("and \(back) is in the mock again: \(says())") {
                    window.firstResponder === mock && says().last?.hasSuffix("!") == true
                }
            }
            await press("<esc>")
            try await hold("which Escape leaves as before") { window.isVisible && commands() && KeyLayer.shared.walk == nil }

            await press("<cr>")
            try await hold("Return asks about building it") { window.attachedSheet != nil }
            await press("<esc>")
            try await hold("which Escape takes back") { window.attachedSheet == nil && commands() }
            await press("<esc>")
            try await hold("and Escape on the board puts it away") { !window.isVisible }
        }

        /// A board with nothing to fetch, each of its mocks this page or the one that is drawn for it.
        static func boardOfDesigns(showing markup: String? = nil) -> DesignBoardWindowController {
            let pages = markup.map { page in DesignDemo.pages.mapValues { _ in page } } ?? DesignDemo.pages
            return DesignBoardWindowController(board: DesignDemo.board, pages: pages) { _ in }
        }
    }
#endif
