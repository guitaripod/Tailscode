import CodingAgentKit
import Foundation

/// Which server keeps the last look at the chats of a server that keeps none.
///
/// opencode keeps no marks, so a chat read on one device stayed unread on every other one until
/// it was opened there too. The bridge on the same machine keeps them instead (marks protocol 2):
/// it stamps a look with its own clock, which is the clock the opencode server beside it dates its
/// chats by, and every device asks it. The machine is matched by address, never by spelling: one
/// profile is saved under its MagicDNS name and the other under its tailnet address. A machine with
/// no bridge keeps the marks on each device, as it always has.
public enum MarkKeepers {
    struct Server: Sendable, Equatable {
        var host: String
        var keeps: Bool
    }

    public typealias Resolver = @Sendable (String) async -> Set<String>

    private static let lock = NSLock()
    nonisolated(unsafe) private static var servers: [String: Server] = [:]
    nonisolated(unsafe) private static var addresses: [String: Set<String>] = [:]
    nonisolated(unsafe) private static var refusals: [String: Date] = [:]
    nonisolated(unsafe) static var resolver: Resolver = { await systemAddresses(of: $0) }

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
        let home = await spellings(of: subject.host)
        for (id, candidate) in candidates
        where !(await spellings(of: candidate.host)).isDisjoint(with: home) {
            return id
        }
        return nil
    }

    /// Sets a keeper aside that answered it keeps no marks for others (a bridge older than marks
    /// protocol 2).
    static func refused(_ profileID: String) {
        lock.withLock { refusals[profileID] = Date() }
    }

    /// Every name and address a host is known by. A lookup that fails is not kept, so a machine
    /// asleep at launch is matched once it answers.
    private static func spellings(of host: String) async -> Set<String> {
        if let known = lock.withLock({ addresses[host] }) { return known }
        let found = await resolver(host)
        var all = found
        all.insert(normalized(host))
        if !found.isEmpty { lock.withLock { addresses[host] = all } }
        return all
    }

    static func normalized(_ host: String) -> String {
        var name = host.lowercased()
        while name.hasSuffix(".") { name.removeLast() }
        return name
    }

    /// The host's addresses as the system resolves them, off the caller's thread: the tailnet's
    /// names resolve through MagicDNS, and an address resolves to itself.
    static func systemAddresses(of host: String) async -> Set<String> {
        await Task.detached(priority: .utility) { () -> Set<String> in
            var hints = addrinfo()
            hints.ai_family = AF_UNSPEC
            #if canImport(Darwin)
                hints.ai_socktype = SOCK_STREAM
            #else
                hints.ai_socktype = Int32(SOCK_STREAM.rawValue)
            #endif
            var list: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, nil, &hints, &list) == 0, let first = list else { return [] }
            defer { freeaddrinfo(first) }
            var found: Set<String> = []
            var cursor: UnsafeMutablePointer<addrinfo>? = first
            while let node = cursor {
                if let text = numericHost(node.pointee) { found.insert(text) }
                cursor = node.pointee.ai_next
            }
            return found
        }.value
    }

    private static func numericHost(_ info: addrinfo) -> String? {
        guard let address = info.ai_addr else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let status = getnameinfo(
            address, info.ai_addrlen, &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST)
        guard status == 0 else { return nil }
        return normalized(
            String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
    }

    static func forgetAllForTesting() {
        lock.withLock {
            servers = [:]
            addresses = [:]
            refusals = [:]
        }
    }
}
