#if DEBUG
    import AppKit
    import CodingAgentKit
    import ObjectiveC
    import TailscodeCore

    /// What `--selftest` holds the keyboard to, with the app itself up in the demo's world and every key
    /// pressed through the application's own queue: whatever a pointer can press in any window has letters
    /// and a name, Tab comes to all of it, Escape puts it away again, and the keys in the chats, in the
    /// lists and in the prompt box do what the app says they do.
    ///
    /// Run in a child, because it needs a running application with windows of its own. None of them is ever
    /// seen, each being transparent from before it is first put up, and the keyboard is never taken from
    /// whoever is at the Mac (`LiveKeys`).
    @MainActor
    enum KeyChecks {
        nonisolated static let spec = "keys-check"
        nonisolated static let isRunning = CommandLine.arguments.contains(spec)

        private static var claims = 0
        private static var posted = 0
        private static var dealtWith = 0

        static func runAsChild() -> Never {
            guard KeyCheckWorld.isApart else {
                print("KEYS_FAILED it only runs in a home of its own, which --selftest makes for it")
                exit(1)
            }
            KeyCheckWorld.enter()
            LiveShot.prepare()
            hideEveryWindow()
            NSEvent.addLocalMonitorForEvents(matching: .applicationDefined) { event in
                guard event.subtype.rawValue == mark else { return event }
                let ticket = event.data1
                MainThread.call { dealtWith = max(dealtWith, ticket) }
                return nil
            }
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            Task { @MainActor in
                do {
                    let notes = try await run()
                    KeyCheckWorld.leave()
                    print("KEYS_NOTES \(notes)")
                    print("KEYS_OK")
                    exit(0)
                } catch {
                    KeyCheckWorld.leave()
                    print("KEYS_FAILED \(error)")
                    exit(1)
                }
            }
            app.run()
            exit(1)
        }

        /// What there is to hold, each part with what it has to say besides that it held.
        private static let parts: [(String, @MainActor (MainWindowController) async throws -> String)] = [
            ("keys", { main in try await theKeysDoWhatTheySay(main); return "" }),
            ("vim", { main in try await vimWorksTheBox(main); return "" }),
            ("windows", everyWindowIsWorkedByKey),
            (partOfItsOwn, chatsWithNoServerAreAnswered),
        ]

        /// The part that has to begin with an app nobody has touched, so it runs in a child of its own.
        private static let partOfItsOwn = "localchats"

        /// One part alone, for a hand looking into it.
        private static let only = ProcessInfo.processInfo.environment["TAILSCODE_KEYS_ONLY"]

        private static func run() async throws -> String {
            guard KeyCheckWorld.holdsOnlyTheDemo else { throw SelfTestFailure("a server that is not the demo's is connected") }
            ThemeSelection.fallbackID = ThemeSelection.systemID
            NSApp.appearance = MacTheme.Chrome.appearance
            let main = MainWindowController()
            let menu = MainMenu(hub: main)
            menu.install()
            main.showWindow(nil)
            LiveKeys.begin()
            KeyLayer.shared.showCaps(false, remembers: false)
            try await hold("the demo's chats are listed and one is open", within: 20) {
                main.sidebar.visible.count > 5 && main.transcript.entry != nil
            }
            var reports: [String] = []
            for (part, check) in parts where only.map({ $0 == part }) ?? (part != partOfItsOwn) {
                step(part)
                let before = claims
                let note = try await check(main)
                reports.append("\(claims - before) claims over \(part)\(note)")
            }
            return reports.joined(separator: ", ")
        }

        static func step(_ name: String) {
            print("KEYS_STEP \(name)")
            fflush(stdout)
        }

        /// Counts a claim that comes true in time, and ends the run on one that does not.
        static func hold(
            _ claim: @autoclosure () -> String, within seconds: Double = 6, _ truth: @MainActor () -> Bool
        ) async throws {
            let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
            while !truth() {
                guard ContinuousClock.now < deadline else { throw SelfTestFailure("\(claim()) · \(whereTheKeyboardIs)") }
                try? await Task.sleep(for: .milliseconds(15))
            }
            claims += 1
        }

        static var whereTheKeyboardIs: String {
            guard let window = NSApp.keyWindow else { return "no window has the keyboard" }
            let holder = window.keyboardHolder
            func name(_ window: NSWindow) -> String {
                guard window.title.isEmpty else { return window.title }
                return String(describing: type(of: window.contentViewController ?? window))
            }
            let first = window.firstResponder.map { String(describing: type(of: $0)) } ?? "nothing"
            let walked = KeyLayer.shared.walked(in: holder).map { ", on “\($0.words)”" } ?? ""
            return "\(first) of \(name(window)) has the keyboard" + (holder === window ? "" : ", in \(name(holder))") + walked
        }

        /// Presses the keys of a script one at a time, each once everything the last one led to is over.
        static func press(_ script: String) async {
            for stroke in KeyStroke.read(script) {
                LiveKeys.settle()
                for isUp in [false, true] {
                    guard let window = NSApp.keyWindow, let event = stroke.event(in: window, isUp: isUp) else { continue }
                    NSApp.postEvent(event, atStart: false)
                }
                await everythingIsDealtWith()
                if tellsAll { print("KEYS_KEY \(stroke.bare.debugDescription) · \(whereTheKeyboardIs)") }
            }
        }

        /// Puts a key down, or lets go of it, for what counts only once it was held.
        static func send(_ script: String, isUp: Bool) async {
            LiveKeys.settle()
            for stroke in KeyStroke.read(script) {
                guard let window = NSApp.keyWindow, let event = stroke.event(in: window, isUp: isUp) else { continue }
                NSApp.postEvent(event, atStart: false)
            }
            await everythingIsDealtWith()
        }

        /// Presses keys one behind the other without waiting for what each of them did, as quick hands do.
        static func burst(_ script: String) async {
            LiveKeys.settle()
            for stroke in KeyStroke.read(script) {
                for isUp in [false, true] {
                    guard let window = NSApp.keyWindow, let event = stroke.event(in: window, isUp: isUp) else { continue }
                    NSApp.postEvent(event, atStart: false)
                }
            }
            await everythingIsDealtWith()
        }

        /// Presses the pointer somewhere, as a hand on a mouse would.
        static func click(in window: NSWindow, at point: NSPoint) async {
            for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                NSEvent.mouseEvent(
                    with: kind, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
                ).map { NSApp.postEvent($0, atStart: false) }
            }
            await everythingIsDealtWith()
        }

        /// Whether to say after each key where it left the keyboard, for a hand looking into a claim that
        /// does not hold.
        private static let tellsAll = ProcessInfo.processInfo.environment["TAILSCODE_KEYS_TRACE"] != nil

        private nonisolated static let mark: Int16 = 0x6B65

        static func everythingIsDealtWith() async {
            posted += 1
            guard
                let event = NSEvent.otherEvent(
                    with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                    context: nil, subtype: mark, data1: posted, data2: 0)
            else { return }
            NSApp.postEvent(event, atStart: false)
            let deadline = ContinuousClock.now.advanced(by: .seconds(4))
            while dealtWith < posted, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(3)) }
            try? await Task.sleep(for: .milliseconds(12))
        }

        /// The windows, sheets and popovers there are besides the chats' own.
        static func others(than main: MainWindowController) -> [NSWindow] {
            NSApp.windows.filter { $0.isVisible && $0.contentView != nil && $0 !== main.window && !isOrnament($0) }
        }

        /// What AppKit puts up by itself beside a window: the backing of a toolbar, a help tag.
        private static func isOrnament(_ window: NSWindow) -> Bool {
            let kind = String(describing: type(of: window))
            return kind.contains("Toolbar") || kind.contains("ToolTip") || kind.contains("StatusBar")
        }

        /// None of them is ever seen, and a popover does not fade: one nobody can see never finishes.
        private static func hideEveryWindow() {
            NotificationCenter.default.addObserver(forName: NSPopover.willShowNotification, object: nil, queue: .main) { note in
                let popover = (note.object as? NSPopover).map(WeakBox.init)
                MainThread.call { popover?.value?.animates = false }
            }
            let original = #selector(NSWindow.order(_:relativeTo:)), replacement = #selector(NSWindow.orderUnseen(_:relativeTo:))
            if let a = class_getInstanceMethod(NSWindow.self, original), let b = class_getInstanceMethod(NSWindow.self, replacement) {
                method_exchangeImplementations(a, b)
            }
            let watch = CFRunLoopObserverCreateWithHandler(kCFAllocatorDefault, CFRunLoopActivity.beforeWaiting.rawValue, true, -100) { _, _ in
                MainThread.call {
                    for window in NSApp.windows where window.isVisible && window.alphaValue > 0 { window.alphaValue = 0 }
                }
            }
            watch.map { CFRunLoopAddObserver(CFRunLoopGetMain(), $0, .commonModes) }
        }

        /// Everything there is to hold, begun at once in two children, or the one part that was asked for.
        static func begin() -> [Child] { only == nil ? [Child(), Child(partOfItsOwn)] : [Child()] }

        /// The self test's side: begun at once, so that it runs beside everything else.
        final class Child {
            private let process = Process()
            private let pipe = Pipe()
            private let home = FileManager.default.temporaryDirectory.appendingPathComponent("tailscode-keys-\(UUID().uuidString)")
            private var startFailure: String?

            fileprivate init(_ part: String? = nil) {
                guard let executable = Bundle.main.executablePath else {
                    startFailure = "no executable path"
                    return
                }
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = ["--bench", KeyChecks.spec]
                process.environment = Self.world(in: home).merging(part.map { ["TAILSCODE_KEYS_ONLY": $0] } ?? [:]) { $1 }
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                process.standardInput = FileHandle.nullDevice
                do {
                    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
                    try process.run()
                } catch {
                    startFailure = "could not start the check: \(error)"
                }
            }

            /// What the check is told of the world: its home, and nothing of what the self test was, which may
            /// have been given a server of somebody's to talk to.
            private static func world(in home: URL) -> [String: String] {
                ProcessInfo.processInfo.environment
                    .filter { !$0.key.hasPrefix("TAILSCODE_") || $0.key.hasPrefix("TAILSCODE_KEYS_") }
                    .merging([
                        KeyCheckWorld.homeKey: home.path, "CLAUDE_CONFIG_DIR": home.appendingPathComponent(".claude").path,
                    ]) { $1 }
            }

            func verdict(timeout: TimeInterval = 180) -> (failure: String?, notes: String) {
                if let startFailure { return (startFailure, "") }
                let deadline = Date().addingTimeInterval(timeout)
                let pid = process.processIdentifier
                var exited = false
                while !exited, Date() < deadline {
                    var status: Int32 = 0
                    let reaped = waitpid(pid, &status, WNOHANG)
                    exited = reaped == pid || reaped == -1
                    if !exited { usleep(50_000) }
                }
                if !exited { kill(pid, SIGKILL) }
                defer {
                    try? FileManager.default.removeItem(at: home)
                    KeyCheckWorld.sweep(after: home)
                }
                let lines = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    .split(separator: "\n").map(String.init)
                func last(_ head: String) -> String? {
                    lines.last { $0.hasPrefix(head) }.map { String($0.dropFirst(head.count)) }
                }
                let place = last("KEYS_STEP ") ?? "the start"
                guard exited else { return ("the check did not finish in \(Int(timeout)) s, at \(place)", "") }
                if let failure = last("KEYS_FAILED ") { return ("\(failure) (\(place))", "") }
                return lines.contains("KEYS_OK") ? (nil, last("KEYS_NOTES ") ?? "") : ("the check ended without a verdict, at \(place)", "")
            }
        }
    }

    extension NSWindow {
        @objc fileprivate func orderUnseen(_ place: NSWindow.OrderingMode, relativeTo other: Int) {
            if place != .out { alphaValue = 0 }
            orderUnseen(place, relativeTo: other)
        }
    }
#endif
