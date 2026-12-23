import AppKit
import CodingAgentKit
import CodingAgentKitApple
import MidgarCore
import TailscodeCore

/// The Claude Code chats already on this Mac, shown with no server between (`LocalChats`).
///
/// The direct build reads their folder where it lies. The App Store's may not look inside before it
/// is given the folder, so it asks once, in a panel that already stands on it, and keeps what it was
/// given as a bookmark that can only read.
@MainActor
enum MacLocalChats {
    static let reading = LocalChatsReading(.mac)

    /// The folder on show, nil until somebody asks for it. A launch that only looks at the app shows
    /// what `TAILSCODE_LOCAL_CHATS` names and never the person's own.
    static var current: LocalChats? {
        #if DEBUG
            if let staged { return staged }
        #endif
        return isLookedAt ? nil : LocalChatsStore.current
    }

    /// Whether this launch only looks at the app, which leaves the person's own folder alone. A check that
    /// brought a home with chats of its own reads those as anybody's.
    private static var isLookedAt: Bool {
        #if DEBUG
            if KeyCheckWorld.hasChatsOfItsOwn { return false }
        #endif
        return StagedRun.isOn
    }

    #if DEBUG
        private static var staged = ProcessInfo.processInfo.environment["TAILSCODE_LOCAL_CHATS"].map {
            LocalChats(id: "local-chats-staged", path: $0)
        }
        private static var stagedCount: Int?

        /// The offer as a Mac with this many chats has it, for a picture.
        static func stageOffer(count: Int) {
            staged = nil
            stagedCount = count
            NotificationCenter.default.post(name: LocalChatsStore.didChange, object: nil)
        }
    #endif

    static func keep(_ chats: LocalChats?) {
        guard !isKeptForThisLaunch(chats) else { return }
        LocalChatsStore.keep(chats)
        if chats == nil { close() }
    }

    /// Puts the folder away for the server that took its place, and its id with it.
    static func handOver() {
        guard !isKeptForThisLaunch(nil) else { return }
        LocalChatsStore.handOver()
        close()
    }

    /// Takes the folder over for a launch that only looks at the app, which writes nothing down.
    private static func isKeptForThisLaunch(_ chats: LocalChats?) -> Bool {
        #if DEBUG
            guard staged != nil || isLookedAt else { return false }
            staged = chats
            NotificationCenter.default.post(name: LocalChatsStore.didChange, object: nil)
            return true
        #else
            return false
        #endif
    }

    /// Whether the chats are one press away: Claude Code's folder is here, it is not on show yet, and
    /// no server of the person's own is saved, which is what the chat list would otherwise hold.
    static var isOffered: Bool {
        current == nil && isKept && !ServerDirectory.shared.waitsForTheMove
            && EmptyWelcome.holdsNoRealServer(ServerDirectory.shared.profiles)
    }

    /// Whether Claude Code has been used on this Mac at all.
    static var isKept: Bool {
        #if DEBUG
            if stagedCount != nil { return true }
        #endif
        return !isLookedAt && LocalChatsFolder.exists(LocalChatsFolder.usual())
    }

    /// How many chats the folder holds, where this copy may look before it is asked.
    static func count() async -> Int? {
        #if DEBUG
            if let stagedCount { return stagedCount }
        #endif
        #if TAILSCODE_MAS
            return nil
        #else
            return await Task.detached(priority: .utility) {
                LocalChatsFolder.count(in: LocalChatsFolder.usual())
            }.value
        #endif
    }

    /// Told whether the chats came on show, each time a folder was asked for.
    typealias Answer = @MainActor (_ isShown: Bool) -> Void

    /// Puts the chats on show: at once where this copy may read the folder, and after the panel where
    /// it has to be given it.
    static func show(over window: NSWindow?, then answered: @escaping Answer) {
        #if TAILSCODE_MAS
            choose(over: window, then: answered)
        #else
            Task {
                switch await read(LocalChatsFolder.usual()) {
                case .chats(let folder, _), .none(let folder): take(folder, then: answered)
                case .project, .elsewhere, .unreadable: choose(over: window, then: answered)
                }
            }
        #endif
    }

    /// Asks for the folder in a panel that already stands on it, so agreeing is one press.
    static func choose(over window: NSWindow?, then answered: @escaping Answer) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.directoryURL = LocalChatsFolder.usual()
        panel.message = reading.panelMessage
        panel.prompt = reading.panelPrompt
        let closed: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let picked = panel.url else { return answered(false) }
            Task {
                let found = await read(picked)
                switch found {
                case .chats(let folder, _), .none(let folder): take(folder, then: answered)
                case .project, .elsewhere, .unreadable:
                    answered(false)
                    refuse(reading.refusal(found) ?? "", over: window, then: answered)
                }
            }
        }
        guard let window else {
            panel.begin(completionHandler: closed)
            return
        }
        panel.beginSheetModal(for: window, completionHandler: closed)
    }

    private static func read(_ folder: URL) async -> LocalChatsFolder.Reading {
        await Task.detached(priority: .userInitiated) { LocalChatsFolder.read(folder) }.value
    }

    /// A server of this Mac lists the same chats, however it was added, and then the folder has nothing
    /// to add: it steps aside rather than have each chat twice.
    static func yieldIfServed(then yielded: @escaping @MainActor () -> Void) {
        guard let watched = current else { return }
        let connected = ServerDirectory.shared.servers
        Task {
            guard await LocalChats.isServed(by: connected), current?.id == watched.id else { return }
            stop()
            yielded()
        }
    }

    /// Puts the chats away, and with them the password a line handed out for them carries.
    static func stop() {
        guard let watched = current else { return }
        try? KeychainSecretStore().removeValue(for: watched.id)
        MidgarLog.info("local chats: put away", category: .connection)
        keep(nil)
    }

    private static func refuse(_ reason: String, over window: NSWindow?, then answered: @escaping Answer) {
        MacDialogs.confirm(
            on: window, title: reading.refusalTitle, body: reason, confirmLabel: reading.chooseAgain,
            destructive: false
        ) {
            choose(over: window, then: answered)
        }
    }

    /// A folder chosen again, or put away and shown again, is the same machine, so its chats keep their pins,
    /// drafts and marks.
    private static func take(_ folder: URL, then answered: Answer) {
        let id = current?.id ?? (isLookedAt ? UUID().uuidString : LocalChatsStore.idForNext)
        let chats = LocalChats(id: id, path: folder.path, bookmark: leave(toRead: folder))
        MidgarLog.info("local chats: on show", category: .connection)
        MidgarSignals.noteScreen("local_chats", feature: true)
        keep(chats)
        answered(true)
    }

    static func makeBackend(for chats: LocalChats) -> any CodingAgentBackend {
        LocalChats.makeBackend(reading: open(chats), readsNamedFiles: false)
    }

    #if TAILSCODE_MAS
        /// The folder as the sandbox let this copy have it, held for as long as it is read.
        private static var held: URL?

        private static func close() {
            held?.stopAccessingSecurityScopedResource()
            held = nil
        }

        private static func leave(toRead folder: URL) -> Data? {
            do {
                return try folder.bookmarkData(
                    options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                    includingResourceValuesForKeys: nil, relativeTo: nil)
            } catch {
                MidgarLog.info("local chats: no bookmark: \(error)", category: .connection)
                return nil
            }
        }

        /// Where the folder is now, opened for reading. A folder that cannot be opened is answered
        /// with its path, and the list then says it cannot be read.
        private static func open(_ chats: LocalChats) -> URL {
            let known = URL(fileURLWithPath: chats.path, isDirectory: true)
            var isStale = false
            guard let bookmark = chats.bookmark,
                let found = try? URL(
                    resolvingBookmarkData: bookmark, options: .withSecurityScope, relativeTo: nil,
                    bookmarkDataIsStale: &isStale),
                found.startAccessingSecurityScopedResource()
            else {
                MidgarLog.info("local chats: the folder's bookmark does not open it", category: .connection)
                return known
            }
            close()
            held = found
            if isStale, let fresh = leave(toRead: found) {
                keep(LocalChats(id: chats.id, path: found.path, bookmark: fresh))
            }
            return found
        }
    #else
        private static func close() {}

        private static func leave(toRead folder: URL) -> Data? { nil }

        private static func open(_ chats: LocalChats) -> URL {
            URL(fileURLWithPath: chats.path, isDirectory: true)
        }
    #endif
}
