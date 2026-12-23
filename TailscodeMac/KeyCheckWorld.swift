#if DEBUG
    import AppKit
    import ObjectiveC
    import TailscodeCore

    /// Where the check of the keys lives: the demo's world and nothing else. It presses keys that open
    /// chats, write drafts and change models, so not one of them may be the person's. The files of the run
    /// are in a home the self test makes and throws away, its settings in a domain named after that home,
    /// its clipboard is one nobody else reads, no saved server is so much as looked up, and it says nothing
    /// to anybody. Two runs at once share none of it: one that turns vim off does so for itself.
    @MainActor
    enum KeyCheckWorld {
        /// What gives a process a home of its own, as far as the system's file calls go.
        nonisolated static let homeKey = "CFFIXED_USER_HOME"
        nonisolated fileprivate static let name = name(of: ProcessInfo.processInfo.environment[homeKey] ?? "")

        private nonisolated static func name(of home: String) -> String {
            prefix + URL(fileURLWithPath: home).lastPathComponent
        }

        private nonisolated static let prefix = "tailscode.keys-check."

        /// Takes away the settings of a run that was ended before it could do so itself.
        nonisolated static func sweep(after home: URL) {
            UserDefaults.standard.removePersistentDomain(forName: name(of: home.path))
        }

        static var isApart: Bool {
            guard let home = ProcessInfo.processInfo.environment[homeKey], !home.isEmpty else { return false }
            return getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) != home } ?? false
        }

        /// The system keeps an empty file for every domain of settings there ever was, so the next run takes those
        /// of the runs that are over.
        private static func sweepSettingsOfOldRuns() {
            guard let home = getpwuid(getuid()).map({ String(cString: $0.pointee.pw_dir) }) else { return }
            let folder = URL(fileURLWithPath: home).appendingPathComponent("Library/Preferences")
            let files = FileManager.default
            let kept = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for file in kept where file.lastPathComponent.hasPrefix(prefix) {
                let changed = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                if let changed, changed.timeIntervalSinceNow < -3600 { try? files.removeItem(at: file) }
            }
        }

        /// Whether Claude Code's folder is one this run made in its own home, so that it may be read.
        nonisolated static let hasChatsOfItsOwn: Bool = {
            guard KeyChecks.isRunning, let home = ProcessInfo.processInfo.environment[homeKey], !home.isEmpty else { return false }
            return LocalChatsFolder.usual().path.hasPrefix(home + "/")
        }()

        static func enter() {
            sweepSettingsOfOldRuns()
            exchange(UserDefaults.self, #selector(getter: UserDefaults.standard), #selector(UserDefaults.checksOwn))
            keepClipboardApart()
            UserDefaults.standard.removePersistentDomain(forName: name)
            UserDefaults.standard.set(true, forKey: "tailscode.vimComposer")
            DemoMode.enterForThisLaunch()
            MacNotifier.setRules(NoticeRules(finish: .never, needsYou: false))
            MacNotifier.setNotifyRunningLow(false)
            PowerStore.update { $0[.sound].isOn = false }
        }

        private static var clipboardIsApart = false

        /// Gives a copy that is driven by keys a clipboard of its own: it cuts and copies as a person would,
        /// and whoever is at the Mac keeps what they copied.
        static func keepClipboardApart() {
            guard !clipboardIsApart else { return }
            clipboardIsApart = true
            exchange(NSPasteboard.self, #selector(getter: NSPasteboard.general), #selector(NSPasteboard.checksOwn))
        }

        static func leave() {
            UserDefaults.standard.removePersistentDomain(forName: name)
            NSPasteboard.general.releaseGlobally()
        }

        static var holdsOnlyTheDemo: Bool {
            let servers = ServerDirectory.shared.savedProfiles
            return !servers.isEmpty && servers.allSatisfy { $0.id.hasPrefix(DemoWorld.profilePrefix) }
        }

        private static func exchange(_ kind: AnyClass, _ original: Selector, _ replacement: Selector) {
            guard let a = class_getClassMethod(kind, original), let b = class_getClassMethod(kind, replacement) else {
                print("KEYS_FAILED \(NSStringFromSelector(original)) could not be stood in for")
                exit(1)
            }
            method_exchangeImplementations(a, b)
        }
    }

    extension UserDefaults {
        nonisolated(unsafe) private static let own: UserDefaults = {
            guard let own = UserDefaults(suiteName: KeyCheckWorld.name) else { fatalError("no settings of its own for the check") }
            return own
        }()

        @objc fileprivate class func checksOwn() -> UserDefaults { own }
    }

    extension NSPasteboard {
        nonisolated(unsafe) private static let own = NSPasteboard(name: NSPasteboard.Name(KeyCheckWorld.name))

        @objc fileprivate class func checksOwn() -> NSPasteboard { own }
    }
#endif
