#if DEBUG
    import AppKit
    import ObjectiveC

    /// Which window would have the keyboard on a Mac somebody is using. A `--shot-live` run never takes it
    /// from whoever is typing, and neither does a check of the keys, so AppKit has no key window to speak of
    /// there; this follows what the app asks for instead, answers for it, and tells the windows as AppKit
    /// would. It begins the first time a drive presses a key or asks where the keyboard is.
    @MainActor
    enum LiveKeys {
        private(set) static var isOn = false
        /// Whether the run really takes the keyboard, which is only for a Mac nobody is at
        /// (`TAILSCODE_LIVE_KEYS=real`). It ends the moment somebody is, and after a minute and a half
        /// whatever happens.
        static let isReal = ProcessInfo.processInfo.environment["TAILSCODE_LIVE_KEYS"] == "real"
        private static let asked = NSPointerArray.weakObjects()
        private static weak var told: NSWindow?

        static func begin() {
            guard !isOn, !isReal, LiveShot.path != nil || KeyChecks.isRunning else { return }
            isOn = true
            KeyCheckWorld.keepClipboardApart()
            exchange(NSWindow.self, #selector(NSWindow.makeKey), #selector(NSWindow.liveMakeKey))
            exchange(
                NSWindow.self, #selector(NSWindow.makeKeyAndOrderFront(_:)), #selector(NSWindow.liveMakeKeyAndOrderFront(_:)))
            exchange(
                NSApplication.self, #selector(getter: NSApplication.keyWindow), #selector(NSApplication.liveKeyWindow))
            exchange(NSView.self, #selector(NSView.acceptsFirstMouse(for:)), #selector(NSView.liveAcceptsFirstMouse(for:)))
            exchange(
                NSApplication.self, #selector(NSApplication.activate(ignoringOtherApps:)),
                #selector(NSApplication.liveActivate(ignoringOtherApps:)))
            settle()
        }

        /// Takes the keyboard of a Mac whose pointer nobody moved for a quarter of an hour, and watches for
        /// a hand to give it back to.
        static func takeForReal() {
            guard isReal, LiveShot.path != nil else { return }
            guard sinceHand > 900 else { return end("somebody was there \(Int(sinceHand)) s ago") }
            KeyCheckWorld.keepClipboardApart()
            NSApp.activate(ignoringOtherApps: true)
            let begun = ProcessInfo.processInfo.systemUptime
            Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
                MainThread.call {
                    let ran = ProcessInfo.processInfo.systemUptime - begun
                    if sinceHand < ran { end("somebody is there") } else if ran > 90 { end("its time is up") }
                }
            }
        }

        private static var sinceHand: TimeInterval {
            [CGEventType.mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel].map {
                CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0)
            }.min() ?? 0
        }

        private static func end(_ why: String) {
            FileHandle.standardOutput.write(Data("LIVEKEYS over, \(why)\n".utf8))
            exit(0)
        }

        private static func exchange(_ kind: AnyClass, _ original: Selector, _ replacement: Selector) {
            guard let a = class_getInstanceMethod(kind, original), let b = class_getInstanceMethod(kind, replacement)
            else { return }
            method_exchangeImplementations(a, b)
        }

        /// The window that was asked to take the keyboard last of those still there, or the sheet on it.
        static var window: NSWindow? {
            let standing = asked.allObjects.compactMap { $0 as? NSWindow }.last { $0.isVisible }
            var window = standing ?? NSApp.windows.first { $0.windowController is MainWindowController && $0.isVisible }
            while let sheet = window?.attachedSheet { window = sheet }
            return window
        }

        /// A popover never has the keyboard in its own name: the window it came out of keeps it, and lends
        /// it on.
        fileprivate static func asks(_ window: NSWindow) {
            guard window.canBecomeKey, NSStringFromClass(type(of: window)) != "_NSPopoverWindow" else { return }
            asked.compact()
            if let at = (0..<asked.count).first(where: { asked.pointer(at: $0) == Unmanaged.passUnretained(window).toOpaque() }) {
                asked.removePointer(at: at)
            }
            asked.addPointer(Unmanaged.passUnretained(window).toOpaque())
            settle()
        }

        /// Tells the window that lost the keyboard and the one that has it now, and the application, which
        /// otherwise beeps at a key instead of handing it to a window it does not know to have the
        /// keyboard. A window that closed says nothing, so this is asked again before every verb.
        static func settle() {
            guard isOn else { return }
            let now = window
            let tells = NSSelectorFromString("_setKeyWindow:")
            if NSApp.responds(to: tells) { NSApp.perform(tells, with: now) }
            guard now !== told else { return }
            let before = told
            told = now
            before?.resignKey()
            now?.becomeKey()
        }
    }

    extension NSWindow {
        @objc fileprivate func liveMakeKey() {
            liveMakeKey()
            LiveKeys.asks(self)
        }

        @objc fileprivate func liveMakeKeyAndOrderFront(_ sender: Any?) {
            liveMakeKeyAndOrderFront(sender)
            LiveKeys.asks(self)
        }
    }

    extension NSView {
        /// AppKit spends the first click in a window the system does not know to have the keyboard on the
        /// window alone, and here that is every window.
        @objc fileprivate func liveAcceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    extension NSApplication {
        @objc fileprivate func liveKeyWindow() -> NSWindow? { LiveKeys.window }

        /// Coming to the front is taking the keyboard from whoever is at the Mac.
        @objc fileprivate func liveActivate(ignoringOtherApps: Bool) {}
    }
#endif
