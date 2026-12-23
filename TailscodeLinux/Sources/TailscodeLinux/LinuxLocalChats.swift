import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import Synchronization
import TailscodeCore

/// The Claude Code chats already on this computer, shown with no server between (`LocalChats`).
///
/// Nothing keeps this app out of their folder, so one press shows them. The folder is asked for only
/// where Claude Code's usual one cannot be read, or the one on show cannot any more.
enum LinuxLocalChats {
    static let reading = LocalChatsReading(.linux)

    /// What a self test shows in place of the person's own folder: none, or the one it brings, which is
    /// written nowhere.
    enum Trial: Sendable {
        case nothing
        case ownFolder(LocalChats?)
    }

    /// Set by a self test, which reads the same on every computer it runs on.
    static var trial: Trial? {
        get { held.withLock { $0 } }
        set { held.withLock { $0 = newValue } }
    }
    private static let held = Mutex<Trial?>(nil)

    /// The folder on show, nil until somebody asks for it.
    static var current: LocalChats? {
        switch trial {
        case nil: return LocalChatsStore.current
        case .nothing: return nil
        case .ownFolder(let chats): return chats
        }
    }

    /// Whether Claude Code has been used on this computer at all.
    static var isKept: Bool {
        if case .nothing = trial { return false }
        return LocalChatsFolder.exists(LocalChatsFolder.usual())
    }

    /// Whether a machine is this computer's folder, by its id alone.
    static func isFolder(_ profileID: String) -> Bool { current?.id == profileID }

    static func keep(_ chats: LocalChats?) {
        if case .ownFolder = trial { trial = .ownFolder(chats) }
        guard trial == nil else {
            NotificationCenter.default.post(name: LocalChatsStore.didChange, object: nil)
            return
        }
        LocalChatsStore.keep(chats)
        SettingsFile.capture()
    }

    /// Puts the folder away for the server that took its place, and its id with it.
    static func handOver() {
        guard trial == nil else { return keep(nil) }
        LocalChatsStore.handOver()
        SettingsFile.capture()
    }

    /// Puts the chats away, and with them the password a line handed out for them carries.
    static func stop() {
        guard let watched = current else { return }
        if trial == nil { LinuxProfileStore().forgetPassword(for: watched.id) }
        AppLog.write(.connection, "local chats: put away")
        keep(nil)
    }

    /// How many chats the folder holds, counted off the GTK thread and told on it.
    static func count(_ told: @escaping @Sendable (Int?) -> Void) {
        Task.detached(priority: .utility) {
            let count = LocalChatsFolder.count(in: LocalChatsFolder.usual())
            Gtk.onMain { told(count) }
        }
    }

    /// Told on the GTK thread whether the chats came on show, each time a folder was asked for.
    typealias Answer = @Sendable (_ isShown: Bool) -> Void

    /// Puts the chats on show at once, or after a panel where their folder has to be found first.
    static func show(over window: Gtk.WeakWidget?, then answered: @escaping Answer) {
        look(in: LocalChatsFolder.usual()) { found in
            switch found {
            case .chats(let folder, _), .none(let folder): take(folder, then: answered)
            case .project, .elsewhere, .unreadable: choose(over: window, then: answered)
            }
        }
    }

    /// Asks for the folder in a panel that already stands on it.
    static func choose(over window: Gtk.WeakWidget?, then answered: @escaping Answer) {
        let usual = LocalChatsFolder.usual()
        let start = LocalChatsFolder.exists(usual) ? usual : LocalChatsFolder.home
        Gtk.selectFolder(parent: window?.widget, initial: start.path) { picked in
            guard let picked else { return Gtk.onMain { answered(false) } }
            look(in: URL(fileURLWithPath: picked, isDirectory: true)) { found in
                switch found {
                case .chats(let folder, _), .none(let folder): take(folder, then: answered)
                case .project, .elsewhere, .unreadable:
                    answered(false)
                    refuse(reading.refusal(found) ?? "", over: window, then: answered)
                }
            }
        }
    }

    private static func refuse(
        _ reason: String, over window: Gtk.WeakWidget?, then answered: @escaping Answer
    ) {
        Dialogs.confirm(
            title: reading.refusalTitle, body: reason, confirmLabel: reading.chooseAgain,
            destructive: false, parent: window?.widget
        ) {
            Gtk.onMain { choose(over: window, then: answered) }
        }
    }

    private static func look(
        in folder: URL, then told: @escaping @Sendable (LocalChatsFolder.Reading) -> Void
    ) {
        Task.detached(priority: .userInitiated) {
            let found = LocalChatsFolder.read(folder)
            Gtk.onMain { told(found) }
        }
    }

    /// A folder chosen again, or put away and shown again, is the same machine, so its chats keep their pins,
    /// drafts and marks.
    private static func take(_ folder: URL, then answered: Answer) {
        AppLog.write(.connection, "local chats: on show")
        let id = current?.id ?? (trial == nil ? LocalChatsStore.idForNext : UUID().uuidString)
        keep(LocalChats(id: id, path: folder.path))
        answered(true)
    }
}
