import Foundation

/// Every name and address one machine is known by, so two saved servers can be told to be on the
/// same machine. One is saved under its MagicDNS name and the other under its tailnet address,
/// and comparing how the hosts are spelled answers "two machines" about one.
public enum MachineAddresses {
    public typealias Resolver = @Sendable (String) async -> Set<String>

    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [String: Set<String>] = [:]
    nonisolated(unsafe) static var resolver: Resolver = { await systemAddresses(of: $0) }

    /// Whether two hosts are one machine: some name or address of one is a name or address of
    /// the other.
    public static func same(_ host: String, _ other: String) async -> Bool {
        if normalized(host) == normalized(other) { return true }
        let spelled = await spellings(of: host)
        return !(await spellings(of: other)).isDisjoint(with: spelled)
    }

    /// Whether two hosts are one machine, or nil when that cannot be told now: they are spelled
    /// differently and one of them did not resolve (the tailnet is off, a name is gone). What is
    /// decided on the answer is undone only by hand, so "cannot tell" is never read as "two
    /// machines".
    public static func relation(_ host: String, _ other: String) async -> Bool? {
        if normalized(host) == normalized(other) { return true }
        let spelled = await resolved(host)
        let others = await resolved(other)
        guard let spelled, let others else { return nil }
        return !others.isDisjoint(with: spelled)
    }

    private static func resolved(_ host: String) async -> Set<String>? {
        let all = await spellings(of: host)
        return all.count > 1 || lock.withLock({ known[host] != nil }) ? all : nil
    }

    /// Every name and address a host is known by. A lookup that fails is not kept, so a machine
    /// asleep at launch is matched once it answers.
    static func spellings(of host: String) async -> Set<String> {
        if let held = lock.withLock({ known[host] }) { return held }
        let found = await resolver(host)
        var all = found
        all.insert(normalized(host))
        if !found.isEmpty { lock.withLock { known[host] = all } }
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
        lock.withLock { known = [:] }
    }
}
