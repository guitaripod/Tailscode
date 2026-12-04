import CodingAgentKit
import Foundation

/// Which server keeps the last look at the chats of a server that keeps none.
///
/// opencode keeps no marks, so a chat read on one device stayed unread on every other one until
/// it was opened there too. The bridge on the same machine keeps them instead (marks protocol 2):
/// it stamps a look with its own clock, which is the clock the opencode server beside it dates its
/// chats by, and every device asks it. The machine is matched by address, never by spelling
/// (``MachineAddresses``). A machine with no bridge keeps the marks on each device, as it always
/// has.
public enum MarkKeepers {
    struct Server: Sendable, Equatable {
        var host: String
        var keeps: Bool
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var servers: [String: Server] = [:]
    nonisolated(unsafe) private static var refusals: [String: Date] = [:]

    /// How long a bridge that answered it keeps no marks for others is passed over before it is
    /// asked again, since it may be updated meanwhile.
    static let refusalPause: TimeInterval = 600

    /// Takes what a listing says about its server: where it is, and whether it keeps marks. Only a
    /// Claude bridge keeps them for others; a server that has reported marks once is one that
    /// keeps them, whatever a later row omits.
    static func learn(_ entries: [SessionEntry]) {
        lock.withLock {
            for entry in entries {
                let keeps =
                    entry.backendType == .claudeCode && entry.session.reportsMarks
                    || servers[entry.profileID]?.keeps == true
                servers[entry.profileID] = Server(host: entry.host, keeps: keeps)
            }
        }
    }

    /// Whether a listing from this server has been read, so its keeper can be named.
    static func knows(_ profileID: String) -> Bool {
        lock.withLock { servers[profileID] != nil }
    }

    /// The server that keeps the read marks of `profileID`'s chats, or nil when none on its
    /// machine can. The same answer on every call, so a press and the look that reads it back go
    /// to the same place.
    static func keeper(for profileID: String) async -> String? {
        let (subject, candidates) = lock.withLock { () -> (Server?, [(String, Server)]) in
            let now = Date()
            let open = servers.filter { id, server in
                server.keeps && id != profileID
                    && (refusals[id].map { now.timeIntervalSince($0) > refusalPause } ?? true)
            }
            return (servers[profileID], open.sorted { $0.key < $1.key })
        }
        guard let subject, !subject.keeps, !candidates.isEmpty else { return nil }
        for (id, candidate) in candidates where await MachineAddresses.same(candidate.host, subject.host) {
            return id
        }
        return nil
    }

    /// Sets a keeper aside that answered it keeps no marks for others (a bridge older than marks
    /// protocol 2).
    static func refused(_ profileID: String) {
        lock.withLock { refusals[profileID] = Date() }
    }

    static func forgetAllForTesting() {
        lock.withLock {
            servers = [:]
            refusals = [:]
        }
        MachineAddresses.forgetAllForTesting()
    }
}
