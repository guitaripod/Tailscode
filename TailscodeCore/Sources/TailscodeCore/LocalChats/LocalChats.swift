import CodingAgentKit
import CodingAgentKitApple
import Foundation

#if os(macOS) || os(Linux)
    import LocalKit
#endif

/// The Claude Code chats kept on the computer the app runs on, read with no server between.
///
/// Somebody who uses Claude Code in a terminal has chats before they have a server. Shown the folder
/// those are in, the app lists them under one more machine, this computer, as live as any server's
/// and free to watch. What it cannot do is answer, which takes a server here (``LocalAnswer``); the
/// day one runs it is saved under this machine's own id, so every chat, draft, pin and open window
/// is still the same one.
///
/// This machine is never among the saved servers. It is no server, so no price counts it, nothing
/// asks it for an update, and it goes with the switch that brought it.
public struct LocalChats: Codable, Equatable, Sendable {
    public let id: String
    /// The folder Claude Code keeps its chats in.
    public var path: String
    /// A sandboxed app's leave to read that folder, which its path alone does not carry.
    public var bookmark: Data?

    public init(id: String = UUID().uuidString, path: String, bookmark: Data? = nil) {
        self.id = id
        self.path = path
        self.bookmark = bookmark
    }

    /// The scheme of an address no request can be made to, which is how the machine is told from a
    /// server wherever only its profile is at hand.
    static let scheme = "claude-code"

    /// The machine as the lists hold it.
    public func profile(on platform: FirstRunPlatform) -> ConnectionProfile {
        ConnectionProfile(
            id: id, name: platform.thisDevice, backend: .claudeCode,
            baseURL: URL(string: "\(Self.scheme)://localhost")!, username: ProbeSweep.bridgeUsername)
    }

    #if os(macOS) || os(Linux)
        /// - Parameters:
        ///   - folder: ``path``, or where a bookmark says that folder is now.
        ///   - readsNamedFiles: whether a picture a chat only names is read where it lies. An app
        ///     that asked for this folder and no other says no.
        public static func makeBackend(
            reading folder: URL, readsNamedFiles: Bool
        ) -> any CodingAgentBackend {
            LocalBackend(folder: folder, readsNamedFiles: readsNamedFiles)
        }
    #endif
}

extension ConnectionProfile {
    /// Whether this is the computer's own folder of chats (``LocalChats``) and no server.
    public var isLocalChats: Bool { baseURL.scheme == LocalChats.scheme }

    /// Whether this is a server of the person's own: not the demo's, this computer's folder or the model inside the device.
    public var isOwnServer: Bool { isServer && !id.hasPrefix(DemoWorld.profilePrefix) }
}

/// Which folder of chats this computer shows, kept between launches. Nil until the person asks for
/// it, and again once a server on this computer takes its place.
public enum LocalChatsStore {
    public static let storageKey = "tailscode.localChats"
    /// Under ``storageKey`` so a store that copies its keys by their beginning takes this one along.
    static let idKey = storageKey + ".id"
    public static let didChange = Notification.Name("tailscode.localChats.didChange")

    nonisolated(unsafe) private static let defaults = UserDefaults.standard

    public static var current: LocalChats? {
        defaults.data(forKey: storageKey).flatMap { try? JSONDecoder().decode(LocalChats.self, from: $0) }
    }

    /// Off is kept as an empty record rather than a missing key: a store that is copied to a file
    /// and back brings a missing key's old value with it.
    public static func keep(_ chats: LocalChats?) {
        let before = current
        guard chats != before else { return }
        defaults.set(chats.flatMap { try? JSONEncoder().encode($0) } ?? Data(), forKey: storageKey)
        if let chats { defaults.set(chats.id, forKey: idKey) }
        if before == nil {
            CleanDesk.shared.keepAllHere()
            NeuralGistDesk.shared.keepAllHere()
        }
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    /// Puts the folder away for a server that took its place. The id is that server's from here on, and the
    /// folder is another machine should it ever be shown again.
    public static func handOver() {
        defaults.set("", forKey: idKey)
        keep(nil)
    }

    /// The id for a folder put on show where none is: the one it had when it was shown last, so its chats
    /// find their drafts, pins and marks again.
    public static var idForNext: String {
        guard let last = defaults.string(forKey: idKey), !last.isEmpty else { return UUID().uuidString }
        return last
    }
}

extension LocalChats {
    /// A server about to be saved, under the id of this computer's folder when that is what it is a
    /// server of: its chats are then the ones already shown, not a second copy of each. Any way in
    /// ends here, a link, a scan or a typed address, because the folder does not care which was used.
    /// A server already saved as this computer's own address is the same case a day later: its
    /// link names the computer as the tailnet does, and is that server and no second one. Another
    /// agent's server answers for none of these chats, wherever it runs.
    public static func adopting(
        _ profile: ConnectionProfile, watched: LocalChats? = LocalChatsStore.current,
        saved: [ConnectionProfile] = []
    ) async -> ConnectionProfile {
        guard !profile.isFormer, let host = profile.baseURL.host else { return profile }
        let port = profile.baseURL.port
        let kept = saved.first {
            $0.isOwnServer && !$0.isFormer && $0.backend == profile.backend && $0.baseURL.port == port
                && MachineAddresses.isLoopback($0.baseURL.host)
        }
        let folder = profile.backend == .claudeCode ? watched : nil
        guard let id = folder?.id ?? kept?.id, id != profile.id, await MachineAddresses.isThisComputer(host)
        else { return profile }
        return ConnectionProfile(
            id: id, name: profile.name, backend: profile.backend, baseURL: profile.baseURL,
            username: profile.username)
    }

    /// Whether a saved server already lists the chats of this computer, which leaves nothing for its
    /// folder to add.
    public static func isServed(by saved: [ConnectionProfile]) async -> Bool {
        for profile in saved where profile.backend == .claudeCode && profile.isOwnServer && !profile.isFormer {
            if let host = profile.baseURL.host, await MachineAddresses.isThisComputer(host) { return true }
        }
        return false
    }
}
