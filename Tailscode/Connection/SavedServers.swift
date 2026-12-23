import CodingAgentKit
import CodingAgentKitApple
import Foundation

/// The saved servers and their passwords, read once and remembered. A screen that asks which servers
/// there are, or for a backend to one, asks on the main thread, and a Keychain read there can hold a
/// phone that is busy or hot for half a second while a conversation opens or moves.
///
/// The app is the only process that writes either, and ``ConnectionController`` writes them only
/// through here, so what is remembered is forgotten as it changes. A reading that found nothing is
/// never kept: before the first unlock everything saved reads as empty (`LockedBoot`).
@MainActor
final class SavedServers {
    private let store: ConnectionProfileStore
    private var remembered: [ConnectionProfile] = []
    private var passwords: [String: String] = [:]

    init(_ store: ConnectionProfileStore) {
        self.store = store
    }

    var directory: URL { store.directory }

    func profiles() throws -> [ConnectionProfile] {
        if remembered.isEmpty { remembered = try store.profiles() }
        return remembered
    }

    func password(for id: String) throws -> String? {
        if let known = passwords[id] { return known }
        let read = try store.password(for: id)
        passwords[id] = read
        return read
    }

    func makeBackend(_ profile: ConnectionProfile, policy: ConnectionPolicy) throws -> (any CodingAgentBackend)? {
        profile.makeBackend(password: try password(for: profile.id), policy: policy)
    }

    func save(_ profile: ConnectionProfile, password: String?) throws {
        defer { forget(profile.id) }
        try store.save(profile, password: password)
    }

    func replace(_ profile: ConnectionProfile, password: String?) throws {
        defer { forget(profile.id) }
        try store.replace(profile, password: password)
    }

    func delete(id: String) throws {
        defer { forget(id) }
        try store.delete(id: id)
    }

    private func forget(_ id: String) {
        remembered = []
        passwords[id] = nil
    }
}
